extends CanvasLayer

const INK := Color("#193745")
const TEAL := Color("#116862")
const RUST := Color("#b24028")
const PAPER := Color("#f1f5f3")
const LINE := Color("#ccdad6")

func _frame(width := 1080) -> VBoxContainer:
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
	frame.custom_minimum_size.x = width
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 0)
	frame.add_child(layout)
	return layout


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
