class_name StrategyLoadPanel
extends CanvasLayer

## 主页与地图共用一个选档入口，-1 表示返回，不改变当前进度。
signal closed(slot: int)

var _previous_focus: Control


func open(saves: StrategySaveSystem) -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	layer = 20
	var shade := ColorRect.new()
	shade.color = Color("#06100ec4")
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.mouse_force_pass_scroll_events = false
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#142820")
	style.border_color = Color("#bfa368")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(24)
	frame.add_theme_stylebox_override("panel", style)
	center.add_child(frame)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	frame.add_child(rows)
	var title := Label.new()
	title.text = "载入战略地图"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#ffdf8b"))
	rows.add_child(title)
	var tip := Label.new()
	tip.text = "每周轮换三个周档，战后另存一份。载入会替换当前进度。"
	tip.add_theme_color_override("font_color", Color("#cfddcf"))
	rows.add_child(tip)

	var slots: Array[int] = []
	for index in range(1, saves.AFTER_BATTLE + 1):
		if FileAccess.file_exists(saves.slot_path(index)):
			slots.append(index)
	slots.sort_custom(func(a: int, b: int) -> bool:
		return FileAccess.get_modified_time(saves.slot_path(a)) > FileAccess.get_modified_time(saves.slot_path(b)))
	if FileAccess.file_exists(saves.path):
		slots.push_front(saves.MANUAL)
	var choices: Array[Button] = []
	for index in slots:
		var entry := saves.load_game(index)
		var caption := "手动存档" if index == saves.MANUAL else "每周自动"
		if index == saves.AFTER_BATTLE:
			caption = "战后自动"
		if entry.is_empty():
			caption += "     ·     " + saves.error
		elif entry.army.disbanded:
			caption += "     第 %d 周    第 %d 日      我军已解散，可复看战报" % [
				StrategyTurnSystem.week_for(entry.day), entry.day]
		else:
			caption += "     第 %d 周    第 %d 日      位置 %s      行动力 %d" % [
				StrategyTurnSystem.week_for(entry.day), entry.day, entry.army.cell, entry.army.ap]
		var button := _button(rows, caption, index)
		button.disabled = entry.is_empty()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if not button.disabled:
			choices.append(button)
	var back := _button(rows, "返回", -1)
	choices.append(back)
	# 遮罩只阻止鼠标，键盘也需留在选档窗口。默认聚焦返回以免误读档。
	for i in choices.size():
		var current := choices[i]
		current.focus_previous = current.get_path_to(choices[i - 1])
		current.focus_next = current.get_path_to(choices[(i + 1) % choices.size()])
		current.focus_neighbor_top = current.focus_previous
		current.focus_neighbor_bottom = current.focus_next
		current.focus_neighbor_left = ^"."
		current.focus_neighbor_right = ^"."
	back.grab_focus()


func _button(rows: VBoxContainer, caption: String, index: int) -> Button:
	var button := Button.new()
	button.name = "Slot%d" % index if index >= 0 else "Back"
	button.text = caption
	button.custom_minimum_size = Vector2(565, 46)
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", Color("#fff6dc"))
	button.add_theme_color_override("font_disabled_color", Color("#e29882"))
	button.pressed.connect(_close.bind(index))
	rows.add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close(-1)


func _close(slot: int) -> void:
	if is_queued_for_deletion():
		return
	if slot < 0 and is_instance_valid(_previous_focus):
		_previous_focus.grab_focus()
	queue_free()
	closed.emit(slot)
