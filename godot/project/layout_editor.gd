class_name LayoutEditor
extends Control
## Lets the player drag the touch controls anywhere, resize them, and go back to
## the defaults. Covers the screen while open; nothing reaches the game.

signal closed

const PANEL_SIZE := Vector2(640, 190)

var controls: TouchControls
var selected := ""

var _before: Array
var _dragging := false
var _grip := Vector2.ZERO
var _panel: PanelContainer
var _hint: Label
var _smaller: Button
var _bigger: Button
var _question: PanelContainer
var _question_text: Label
var _on_yes: Callable


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	_before = controls.layout.copy()

	_panel = _make_panel()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_panel.add_child(column)
	_hint = _make_label("")
	column.add_child(_hint)
	var size_row := _make_row(column)
	_smaller = _add_button(size_row, "SMALLER", _resize.bind(-0.1))
	_bigger = _add_button(size_row, "BIGGER", _resize.bind(0.1))
	_add_button(size_row, "DEFAULT", ask_reset)
	var end_row := _make_row(column)
	_add_button(end_row, "CANCEL", ask_cancel)
	_add_button(end_row, "SAVE", ask_save)

	_question = _make_panel()
	var question_column := VBoxContainer.new()
	question_column.add_theme_constant_override("separation", 20)
	_question.add_child(question_column)
	_question_text = _make_label("")
	question_column.add_child(_question_text)
	var answers := _make_row(question_column)
	_add_button(answers, "NO", _answer.bind(false))
	_add_button(answers, "YES", _answer.bind(true))
	_question.hide()

	resized.connect(_place_panels)
	_select("")
	_place_panels()


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.07, 0.04, 0.95)
	style.border_color = Color(0.4, 1, 0.5, 0.7)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size = PANEL_SIZE
	add_child(panel)
	return panel


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	return label


func _make_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	return row


func _add_button(row: HBoxContainer, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = Vector2(180, 60)
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(action)
	row.add_child(button)
	return button


## Puts the panel where it covers the fewest controls.
func _place_panels() -> void:
	var extent := _panel.get_combined_minimum_size()
	_panel.size = extent
	var middle := (size - extent) * 0.5
	var best := middle
	var fewest := INF
	for y: float in [middle.y, 12.0, size.y - extent.y - 12.0]:
		var spot := Rect2(Vector2(middle.x, y), extent)
		var covered := 0
		for id in controls.control_names():
			var radius := controls.radius_of(id)
			var nearest := controls.place_of(id).clamp(spot.position, spot.end)
			if nearest.distance_to(controls.place_of(id)) < radius:
				covered += 1
		if covered < fewest:
			fewest = covered
			best = spot.position
	_panel.position = best
	_question.size = _question.get_combined_minimum_size()
	_question.position = (size - _question.size) * 0.5


func _select(id: String) -> void:
	selected = id
	_hint.text = "Drag any control to move it." if id.is_empty() else \
			"%s selected, size %d%%. Drag to move it." % [id, roundi(controls.layout.scale_of(id) * 100)]
	_smaller.disabled = id.is_empty() or controls.layout.scale_of(id) <= ControlLayout.SMALLEST
	_bigger.disabled = id.is_empty() or controls.layout.scale_of(id) >= ControlLayout.LARGEST
	controls.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _question.visible:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var id := controls.control_at(event.position)
			_select(id)
			_dragging = not id.is_empty()
			if _dragging:
				_grip = controls.place_of(id) - event.position
		elif _dragging:
			_dragging = false
			_panel.show()
			_place_panels()
	elif event is InputEventMouseMotion and _dragging:
		_panel.hide() # out of the way, so a control can go anywhere
		controls.layout.move(selected, event.position + _grip, controls.radius_of(selected), size)
		controls.queue_redraw()


func _resize(change: float) -> void:
	if selected.is_empty():
		return
	var at := controls.place_of(selected)
	controls.layout.resize(selected, snappedf(controls.layout.scale_of(selected) + change, 0.1))
	controls.layout.move(selected, at, controls.radius_of(selected), size)
	_select(selected)


func has_changes() -> bool:
	return controls.layout.copy() != _before


func ask_save() -> void:
	if has_changes():
		_ask("Save this layout?\nAre you sure?", _save)
	else:
		closed.emit()


func ask_reset() -> void:
	_ask("Put every control back to its default place and size?\nAre you sure?", _reset)


func ask_cancel() -> void:
	if _question.visible:
		_answer(false)
	elif has_changes():
		_ask("Leave without saving your changes?\nAre you sure?", _discard)
	else:
		closed.emit()


func _ask(text: String, on_yes: Callable) -> void:
	_question_text.text = text
	_on_yes = on_yes
	_panel.hide()
	_question.show()
	_place_panels()


func _answer(yes: bool) -> void:
	_question.hide()
	_panel.show()
	if yes:
		_on_yes.call()


func _save() -> void:
	if controls.layout.save():
		closed.emit()
	else:
		_hint.text = "The layout could not be saved. Is there enough free space?"


func _reset() -> void:
	controls.layout.clear()
	if controls.layout.save():
		_before = controls.layout.copy()
	_select("")
	_place_panels()


func _discard() -> void:
	controls.layout.restore(_before)
	closed.emit()
