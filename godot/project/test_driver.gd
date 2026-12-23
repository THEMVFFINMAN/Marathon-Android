extends Node
## Runs timed steps against the engine, for automated checks. Used with
##   --steps="6 shot C:/x/title.png;7 tap 40;9 down 26;11 up 26;12 quit"
## Each step is: <seconds since the first frame> <command> [arguments]
##   shot <png>     save the engine's frame     window <png>  save the whole window
##   tap|down|up <SDL scancode>                 click <x> <y> in engine pixels
##   touch|drag|release <finger> <x> <y> in window pixels
##   press <x> <y> <x2> <y2> hold, drag to the second point and let go, as a mouse
##   button <text>  press the layout editor's button with this text
##   controls       print where the touch controls are and what the editor shows
##   pad <button> <1 or 0>   a game controller's button, by Godot's number
##   axis <axis> <value>     one of its sticks or triggers
##   feel           print the open weapon picker and the controller's buttons
##   settings       print the engine's settings that the menus show
##   speed          print the player's speed over the last half second
##   suspend|resume                             as when the app is backgrounded
##   move <dx> <dy> relative mouse motion       quit

var engine: AlephOneEngine
var steps: PackedStringArray
var _time := 0.0
var _frames := 0
var _serial_frames := 0
var _peak := -200.0
var _last_drag := {}
var _speeds: Array[Vector2] = []


func _ready() -> void:
	print("Driver: %s, view %s" % [DisplayServer.get_name(), get_viewport().get_visible_rect().size])


func count_frame() -> void:
	_serial_frames += 1


func _process(delta: float) -> void:
	if _serial_frames == 0:
		return # still starting, which takes longer on a busy machine
	_time += delta
	_speeds.append(engine.get_player_velocity())
	if _speeds.size() > 30:
		_speeds.pop_front()
	_frames += 1
	_peak = maxf(_peak, AudioServer.get_bus_peak_volume_left_db(0, 0))
	while not steps.is_empty():
		var parts := steps[0].strip_edges().split(" ", false)
		if parts.size() < 2:
			steps.remove_at(0)
			continue
		if _time < float(parts[0]):
			return
		steps.remove_at(0)
		_run(parts)


func _run(parts: PackedStringArray) -> void:
	print("[%.1fs] %s | state %d, engine frames %d, host frames %d, size %s, audio peak %.1f dB" % [
		_time, " ".join(parts.slice(1)), engine.get_state(), _serial_frames, _frames, engine.get_frame_size(), _peak])
	_peak = -200.0
	match parts[1]:
		"shot":
			var image := engine.get_image()
			if image:
				image.save_png(parts[2])
			else:
				printerr("The engine has not produced a frame")
		"window":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(parts[2])
		"tap":
			engine.send_key(int(parts[2]), true)
			await get_tree().create_timer(0.1).timeout
			engine.send_key(int(parts[2]), false)
		"down":
			engine.send_key(int(parts[2]), true)
		"up":
			engine.send_key(int(parts[2]), false)
		"click":
			var at := Vector2i(int(parts[2]), int(parts[3]))
			engine.send_mouse_motion(at, Vector2i.ZERO)
			engine.send_mouse_button(1, true, at)
			await get_tree().create_timer(0.1).timeout
			engine.send_mouse_button(1, false, at)
		"move":
			engine.send_mouse_motion(Vector2i.ZERO, Vector2i(int(parts[2]), int(parts[3])))
		"touch", "release":
			var touch := InputEventScreenTouch.new()
			touch.index = int(parts[2])
			touch.position = Vector2(float(parts[3]), float(parts[4]))
			touch.pressed = parts[1] == "touch"
			_last_drag[touch.index] = touch.position
			_send(touch)
		"drag":
			var drag := InputEventScreenDrag.new()
			drag.index = int(parts[2])
			drag.position = Vector2(float(parts[3]), float(parts[4]))
			drag.relative = drag.position - _last_drag.get(drag.index, drag.position)
			_last_drag[drag.index] = drag.position
			_send(drag)
		"press":
			var from := Vector2(float(parts[2]), float(parts[3]))
			var to := Vector2(float(parts[4]), float(parts[5])) if parts.size() > 5 else from
			_mouse(from, true)
			if to != from:
				var motion := InputEventMouseMotion.new()
				motion.position = to
				motion.global_position = to
				motion.relative = to - from
				motion.button_mask = MOUSE_BUTTON_MASK_LEFT
				_send(motion)
			_mouse(to, false)
		"button":
			var found := false
			for button: Button in get_parent()._touch.find_children("*", "Button", true, false):
				if button.text == parts[2] and button.is_visible_in_tree() and not found:
					found = true
					var spot := button.get_global_rect().get_center()
					if not get_viewport().get_visible_rect().has_point(spot):
						printerr("ERROR: %s is off the screen at %s" % [button.text, spot])
					_mouse(spot, true)
					_mouse(spot, false)
			if not found:
				printerr("ERROR: no button ", parts[2])
		"menu": # presses the word, switch or saved game with this label
			var label := " ".join(parts.slice(2))
			var spots: Array[Vector2] = get_parent()._menus.spots(label)
			if spots.is_empty():
				printerr("ERROR: no menu item ", label)
			else:
				if not get_viewport().get_visible_rect().has_point(spots[0]):
					printerr("ERROR: %s is off the screen at %s" % [label, spots[0]])
				_mouse(spots[0], true)
				_mouse(spots[0], false)
		"page":
			get_parent()._menus.describe()
		"controls":
			_print_controls(get_parent()._touch)
		"tilt": # turns the phone by <right> <up> degrees over <seconds>
			var turn := Vector3(deg_to_rad(float(parts[3])), -deg_to_rad(float(parts[2])), 0)
			for i in 30:
				get_parent()._touch.tilt(turn / float(parts[4]), float(parts[4]) / 30.0)
				await get_tree().process_frame
		"pad":
			var button := InputEventJoypadButton.new()
			button.button_index = int(parts[2]) as JoyButton
			button.pressed = int(parts[3]) > 0
			_send(button)
		"axis":
			var motion := InputEventJoypadMotion.new()
			motion.axis = int(parts[2]) as JoyAxis
			motion.axis_value = float(parts[3])
			_send(motion)
		"feel":
			print(get_parent()._touch.picker.describe())
			print("MAP ", PadMap.ACTIONS.keys().map(func(id: String) -> String: return id + "=" + get_parent()._pad.map.describe(id)))
		"settings":
			var text := "SETTINGS"
			for id: String in ["crosshairs", "hd_textures", "hd_sprites", "can_cheat", "unsaved", "smooth", "wide_view"]:
				text += " %s=%d" % [id, engine.get_setting(id)]
			print(text)
		"speed":
			var low := _speeds[0]
			var high := _speeds[0]
			var total := Vector2.ZERO
			for speed in _speeds:
				low = low.min(speed)
				high = high.max(speed)
				total += speed
			print("SPEED average %.4v lowest %.4v highest %.4v, mouse mode %d" % [total / _speeds.size(), low, high, Input.mouse_mode])
		"suspend":
			engine.suspend()
		"resume":
			engine.resume()
		"quit":
			get_tree().quit()


## Handed to the viewport, as headless runs have no window to deliver input and
## a window's own coordinates are scaled.
func _send(event: InputEvent) -> void:
	get_viewport().push_input(event, true)


func _mouse(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.global_position = at
	event.pressed = pressed
	_send(event)


func _print_controls(touch: TouchControls) -> void:
	var text := "CONTROLS editing=%s" % (touch.editor != null)
	for id in touch.control_names():
		text += " | %s %.0v r%.0f" % [id, touch.place_of(id), touch.radius_of(id)]
	print(text)
	print("SHOWN ", touch.shown())
	if touch.editor:
		for button in touch.editor.find_children("*", "Button", true, false):
			if button.is_visible_in_tree():
				print("  EDITOR %s at %.0v size %.0v" % [button.text, button.get_global_rect().get_center(), button.size])
		for label in touch.editor.find_children("*", "Label", true, false):
			if label.is_visible_in_tree():
				print("  TEXT ", label.text)
