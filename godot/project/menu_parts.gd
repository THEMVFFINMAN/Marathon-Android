class_name MenuParts
## The pieces the menus are made of, sized for fingers.

const GREEN := Color(0.0, 1.0, 0.05)
const PALE := Color(0.75, 0.95, 0.8)
const LINE := Color(0.25, 0.75, 1.0)


## A word to press: Marathon's own lettering, or plain text without a picture.
class Word extends BaseButton:
	var label := ""
	var picture: Texture2D
	var height := 50.0
	var side := 0.5 # where the word sits: 0 left, 0.5 centre, 1 right

	func _init(text: String, file := "", word_height := 50.0, at := 0.5) -> void:
		label = text
		height = word_height
		side = at
		focus_mode = FOCUS_NONE
		if file:
			picture = load("res://ui/%s.png" % file)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _word_size() -> Vector2:
		if picture:
			return picture.get_size() * height / picture.get_height()
		return get_theme_default_font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, int(height * 0.6))

	func _get_minimum_size() -> Vector2:
		return Vector2(_word_size().x + 24.0, height + 26.0)

	func _draw() -> void:
		var extent := _word_size()
		var at := Vector2((size.x - extent.x - 24.0) * side + 12.0, (size.y - extent.y) * 0.5)
		var shade := Color(1, 1, 1, 0.35) if disabled else Color(0.5, 0.6, 0.5) if button_pressed or is_pressed() else Color.WHITE
		if picture:
			draw_texture_rect(picture, Rect2(at, extent), false, shade)
		else:
			var font := get_theme_default_font()
			var points := int(height * 0.6)
			draw_string(font, at + Vector2(0, font.get_ascent(points)), label, HORIZONTAL_ALIGNMENT_LEFT, -1, points, GREEN * shade)


## A labelled slider. The whole row can be dragged.
class ValueSlider extends Control:
	signal changed(value: int)
	var label := ""
	var lowest := 0
	var highest := 10
	var step := 1
	var value := 0
	var describe: Callable # value -> text
	var _sliding := false

	func _init(text: String, from: int, to: int, by: int, now: int, words: Callable) -> void:
		label = text
		lowest = from
		highest = to
		step = by
		value = clampi(now, from, to)
		describe = words
		custom_minimum_size = Vector2(320, 84)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_sliding = event.pressed
			if _sliding:
				_move(event.position.x)
		elif event is InputEventMouseMotion and _sliding:
			_move(event.position.x)

	func _move(x: float) -> void:
		var part := clampf((x - 18.0) / (size.x - 36.0), 0.0, 1.0)
		var now := lowest + roundi(part * (highest - lowest) / step) * step
		if now != value:
			value = now
			queue_redraw()
			changed.emit(value)

	## For a game controller.
	func nudge(steps: int) -> void:
		var now := clampi(value + steps * step, lowest, highest)
		if now != value:
			value = now
			queue_redraw()
			changed.emit(value)

	func _draw() -> void:
		var font := get_theme_default_font()
		draw_string(font, Vector2(4, 28), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, PALE)
		draw_string(font, Vector2(0, 28), describe.call(value), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 4, 24, GREEN)
		var y := 58.0
		var x := 18.0 + (size.x - 36.0) * (value - lowest) / float(highest - lowest)
		draw_line(Vector2(18, y), Vector2(size.x - 18, y), Color(1, 1, 1, 0.25), 8.0)
		draw_line(Vector2(18, y), Vector2(x, y), LINE, 8.0)
		draw_circle(Vector2(x, y), 17.0, Color(0.02, 0.05, 0.12))
		draw_circle(Vector2(x, y), 14.0, PALE)


## A labelled on/off switch.
class Switch extends BaseButton:
	var label := ""

	func _init(text: String, on: bool) -> void:
		label = text
		toggle_mode = true
		button_pressed = on
		focus_mode = FOCUS_NONE
		custom_minimum_size = Vector2(320, 66)
		toggled.connect(func(_on: bool) -> void: queue_redraw())

	func _draw() -> void:
		draw_string(get_theme_default_font(), Vector2(4, size.y * 0.5 + 9), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - 90, 24, PALE)
		var box := Rect2(size.x - 80, size.y * 0.5 - 18, 72, 36)
		draw_rect(box, Color(0.0, 0.35, 0.1, 0.9) if button_pressed else Color(0, 0, 0, 0.5))
		draw_rect(box, GREEN if button_pressed else Color(1, 1, 1, 0.4), false, 2.0)
		var knob := box.position + Vector2(54 if button_pressed else 18, 18)
		draw_circle(knob, 13.0, GREEN if button_pressed else Color(1, 1, 1, 0.5))


## A line that says what is chosen, and is pressed to change it.
class Choice extends BaseButton:
	var label := ""
	var words := ""

	func _init(text: String, now: String) -> void:
		label = text
		words = now
		focus_mode = FOCUS_NONE
		custom_minimum_size = Vector2(320, 48)

	func say(now: String) -> void:
		words = now
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		draw_string(font, Vector2(4, size.y * 0.5 + 9), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, PALE)
		draw_string(font, Vector2(0, size.y * 0.5 + 9), words, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 8, 23, GREEN)
		draw_line(Vector2(4, size.y - 1), Vector2(size.x - 4, size.y - 1), Color(1, 1, 1, 0.15))


## One saved game in the list: its map, level, playing time and date.
class SaveRow extends BaseButton:
	var save := {}
	var label := ""
	var _map: Texture2D

	func _init(entry: Dictionary) -> void:
		save = entry
		label = entry.level
		toggle_mode = true
		focus_mode = FOCUS_NONE
		mouse_filter = MOUSE_FILTER_PASS # so that dragging scrolls the list
		custom_minimum_size = Vector2(300, 112)
		size_flags_horizontal = SIZE_EXPAND_FILL
		toggled.connect(func(_on: bool) -> void: queue_redraw())
		var image := Image.new()
		if not entry.map.is_empty() and image.load_png_from_buffer(entry.map) == OK:
			_map = ImageTexture.create_from_image(image)

	func _draw() -> void:
		var font := get_theme_default_font()
		var box := Rect2(Vector2(2, 2), size - Vector2(4, 4))
		draw_rect(box, Color(0.05, 0.25, 0.5, 0.75) if button_pressed else Color(0, 0, 0, 0.55))
		draw_rect(box, LINE if button_pressed else Color(1, 1, 1, 0.2), false, 2.0)
		var picture := Rect2(10, 10, 138, size.y - 20)
		if _map:
			# Fill the frame from the middle of the map, where the player is.
			var whole := _map.get_size()
			var part := picture.size * minf(whole.x / picture.size.x, whole.y / picture.size.y)
			draw_texture_rect_region(_map, picture, Rect2((whole - part) * 0.5, part))
		var room := size.x - 176
		draw_string(font, Vector2(164, 38), save.name if save.name else save.level, HORIZONTAL_ALIGNMENT_LEFT, room, 27, GREEN)
		draw_string(font, Vector2(164, 68), ("%s, played %s" % [save.level, save.played]) if save.name else "Played " + save.played, HORIZONTAL_ALIGNMENT_LEFT, room, 20, PALE)
		draw_string(font, Vector2(164, 95), "Saved " + save.time, HORIZONTAL_ALIGNMENT_LEFT, room, 20, PALE)
