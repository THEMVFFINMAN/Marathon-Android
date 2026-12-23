class_name TouchControls
extends Control
## On-screen controls: a floating stick on the left, drag to look on the right,
## and buttons. Hidden in menus, where a touch acts as a mouse click. The stick
## sets a speed: a light push walks slowly and a full push runs. It must never
## press the run key, which Marathon treats as "use" when tapped twice.

signal button_pressed

const STICK_RADIUS := 95.0
const STICK_DEAD_ZONE := 0.15
const LOOK_SPEED := 1.1 # times the "Touch Look Speed" setting
const MARGIN := 24.0
const STICK_REST_HEIGHT := 330.0
const STICK := "STICK"
const BOTH_TRIGGERS := -1 # stands for the two keys below in the list of buttons
const TRIGGERS := [Scancodes.SPACE, Scancodes.LEFT_SHIFT]
const EDIT_BUTTON := Rect2(24, -84, 230, 60) # from the bottom left

var engine: AlephOneEngine
var layout := ControlLayout.new()
var options := TouchOptions.new()
var editor: LayoutEditor
var pad_in_use := false # a game controller is doing the work
var pad_device := 0 # which one
var picker := WeaponPicker.new()
var offer_editor := true # a button in menus that opens it
var enabled := true:
	set(value):
		enabled = value
		visible = value
		_release_all()
		if editor and not value:
			editor.ask_cancel()

## Buttons: label, scancode, anchor in the window (0..1), offset, radius, look.
## Dragging a "look" button also aims, so one thumb can fire and turn.
## The bottom corners are left clear for the game's own radar and weapon panels.
const PLAY_BUTTONS := [
	["FIRE", Scancodes.SPACE, Vector2(1, 1), Vector2(-115, -255), 70.0, true],
	["ALT", Scancodes.LEFT_SHIFT, Vector2(1, 1), Vector2(-262, -222), 48.0, true],
	["BOTH", BOTH_TRIGGERS, Vector2(1, 1), Vector2(-212, -338), 42.0, true],
	["USE", Scancodes.TAB, Vector2(1, 1), Vector2(-85, -395), 48.0, false],
	["NEXT", Scancodes.R, Vector2(1, 0), Vector2(-60, 170), 38.0, false],
	["PREV", Scancodes.F, Vector2(1, 0), Vector2(-150, 170), 38.0, false],
	["MAP", Scancodes.M, Vector2(1, 0), Vector2(-60, 60), 38.0, false],
	["MENU", Scancodes.ESCAPE, Vector2(0, 0), Vector2(60, 60), 38.0, false],
]
## Beside the MAP button while the map is open, on the side with more room.
const ZOOM_BUTTONS := [
	["+", Scancodes.EQUALS, Vector2.ZERO, Vector2(1, 0), 38.0, false],
	["-", Scancodes.MINUS, Vector2.ZERO, Vector2(2, 0), 38.0, false],
]
const TAP_TIME := 200 # milliseconds; a longer touch is not a tap
const TAP_TRAVEL := 18.0 # nor is one that slides further than this
const TAP_AGAIN := 300 # milliseconds in which a second touch keeps firing
const TAP_SHOT := 80 # milliseconds a key is held for a tap
const HIGH := 0.4 # taps above this part of the screen are high ones
const DEGREES_PER_STEP := 0.3516 # the engine's turn for one step of look input
const TILT_NOISE := 0.02 # radians a second; a phone lying still reports this much
const USE := "USE"
const USE_LINGER := 0.25 # seconds it stays after its target is gone, so it does not flicker
const USE_LABELS := {
	AlephOneEngine.USE_DOOR: "DOOR",
	AlephOneEngine.USE_SWITCH: "SWITCH",
	AlephOneEngine.USE_SAVE: "SAVE",
	AlephOneEngine.USE_TERMINAL: "READ",
	AlephOneEngine.USE_RECHARGE: "CHARGE",
	AlephOneEngine.USE_RESTART: "RESTART",
}
const TERMINAL_BUTTONS := [
	["NEXT", Scancodes.SPACE, Vector2(1, 1), Vector2(-105, -150), 70.0, false],
	["BACK", Scancodes.UP, Vector2(0, 1), Vector2(105, -150), 60.0, false],
	["EXIT", Scancodes.ESCAPE, Vector2(1, 0), Vector2(-60, 60), 42.0, false],
]

var _state := AlephOneEngine.STATE_MENU
var _picture := false # a chapter picture is showing; a tap goes on
var _buttons := []
var _map_open := false
var _use := AlephOneEngine.USE_NOTHING # what the USE button is showing
var _use_lost := 0.0 # seconds since its target went away
var _weapon_finger := -1 # on NEXT or PREV; what it does is decided when it lifts
var _weapon_code := 0
var _weapon_since := 0
var _pick_finger := -1 # on the open picker
var _taps := {} # scancode -> when to let go of it
var _held := {} # finger -> index in _buttons
var _keys := {} # scancode -> how many fingers hold it
var _shot := [] # keys held by tapping the screen
var _use_ends := 0 # when to let go of the use key after lifting the stick, or 0
var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _stick_at := Vector2.ZERO
var _look_finger := -1
var _look_at := Vector2.ZERO # where that finger came down
var _look_rest := Vector2.ZERO
var _look_since := 0 # when the looking finger came down
var _look_travel := 0.0
var _look_fires := false # it came down right after a tap, and keeps firing
var _tapped_at := -TAP_AGAIN
var _tap_ends := 0 # when to let go of the trigger after a tap, or 0
var _tilt_rest := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	layout.load_saved()
	options.load_saved()
	picker.engine = engine
	picker.top_level = true # its look does not depend on these controls
	add_child(picker)


func _process(delta: float) -> void:
	self_modulate.a = 1.0 if editor else clampf(options.value("button_opacity") / 100.0, 0.1, 1.0)
	for code: int in _taps.keys():
		if Time.get_ticks_msec() >= _taps[code]:
			_taps.erase(code)
			_hold(code, false)
	if editor:
		return
	var state := engine.get_state() if engine.is_running() else AlephOneEngine.STATE_MENU
	var picture := engine.is_running() and engine.is_showing_picture()
	if state == _state and picture == _picture:
		if state == AlephOneEngine.STATE_PLAYING:
			_update_hints(delta)
			if _weapon_finger >= 0 and not picker.visible and Time.get_ticks_msec() - _weapon_since >= WeaponPicker.HOLD_TIME * 1000:
				picker.open()
				if picker.visible:
					_pick_finger = _weapon_finger
			if _tap_ends and Time.get_ticks_msec() >= _tap_ends:
				_tap_ends = 0
				_shoot([])
			if _use_ends and Time.get_ticks_msec() >= _use_ends:
				_use_ends = 0
				_hold(Scancodes.TAB, false)
			if (enabled or pad_in_use) and options.is_on("tilt"):
				tilt(Input.get_gyroscope(), delta)
		return
	_release_all()
	_state = state
	_picture = picture
	_map_open = false
	_use = AlephOneEngine.USE_NOTHING
	_buttons = {
		AlephOneEngine.STATE_PLAYING: PLAY_BUTTONS,
		AlephOneEngine.STATE_TERMINAL: TERMINAL_BUTTONS,
	}.get(state, [])
	# In menus a touch is a mouse click; in the game it must not also fire.
	Input.emulate_mouse_from_touch = state == AlephOneEngine.STATE_MENU
	queue_redraw()


## Shows the USE button only when it would do something, and the zoom buttons
## only with the map.
func _update_hints(delta: float) -> void:
	engine.set_auto_fire((enabled or pad_in_use) and options.is_on("auto_fire"))
	var use := engine.get_use_target()
	_use_lost = 0.0 if use != AlephOneEngine.USE_NOTHING else _use_lost + delta
	if use != _use and (use != AlephOneEngine.USE_NOTHING or _use_lost >= USE_LINGER):
		_use = use
		queue_redraw()
	if engine.is_map_open() != _map_open:
		_map_open = not _map_open
		for finger in _held.keys():
			if _held[finger] >= PLAY_BUTTONS.size():
				_release(finger)
		# Added at the end, so buttons already held keep their numbers.
		_buttons = PLAY_BUTTONS + ZOOM_BUTTONS if _map_open else PLAY_BUTTONS
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_all()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if editor or not enabled:
		return
	if _state == AlephOneEngine.STATE_MENU:
		# Touches arrive here as mouse clicks too, which is what the game uses.
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and offer_editor and not _picture and _edit_button().has_point(event.position):
			get_viewport().set_input_as_handled()
			if not event.pressed:
				open_editor()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()


func _edit_button() -> Rect2:
	return Rect2(EDIT_BUTTON.position + Vector2(0, size.y), EDIT_BUTTON.size)


## Opens the screen for moving the controls. The game sleeps until it closes.
func open_editor() -> void:
	_release_all()
	engine.suspend()
	_buttons = PLAY_BUTTONS
	editor = LayoutEditor.new()
	editor.controls = self
	editor.closed.connect(_close_editor)
	add_child(editor)
	queue_redraw()


func _close_editor() -> void:
	editor.queue_free()
	editor = null
	engine.resume()
	_buttons = []
	_state = -1 # set everything up again for whatever the game is doing now
	queue_redraw()


func control_names() -> Array:
	return PLAY_BUTTONS.map(func(button: Array) -> String: return button[0]) + [STICK]


func place_of(id: String) -> Vector2:
	if id == STICK:
		return _stick_rest()
	for button in PLAY_BUTTONS:
		if button[0] == id:
			return _center(button)
	return Vector2.ZERO


func radius_of(id: String) -> float:
	if id == STICK:
		return STICK_RADIUS * layout.scale_of(STICK)
	for button in PLAY_BUTTONS:
		if button[0] == id:
			return _radius(button)
	return 0.0


## The control under a point, or "". Buttons win over the stick, which is larger.
func control_at(at: Vector2) -> String:
	var index := _button_at(at)
	if index >= 0:
		return _buttons[index][0]
	return STICK if at.distance_to(_stick_rest()) <= radius_of(STICK) else ""


## The nearest button that reaches this point, or -1.
func _button_at(at: Vector2) -> int:
	var found := -1
	var nearest := 1.15 # a little beyond the edge still counts
	for i in _buttons.size():
		if not _is_shown(i):
			continue
		var reach := at.distance_to(_center(_buttons[i])) / _radius(_buttons[i])
		if reach <= nearest:
			nearest = reach
			found = i
	return found


func _is_shown(index: int) -> bool:
	return _buttons[index][0] != USE or editor != null or _use != AlephOneEngine.USE_NOTHING or index in _held.values()


func _label(button: Array) -> String:
	return USE_LABELS.get(_use, USE) if button[0] == USE and not editor else button[0]


## What can be pressed now and where, for automated checks.
func shown() -> String:
	var found := PackedStringArray()
	for i in _buttons.size() if enabled else 0:
		if _is_shown(i):
			found.append("%s %.0v" % [_label(_buttons[i]), _center(_buttons[i])])
	return " | ".join(found)


func _is_custom(button: Array) -> bool:
	return button in PLAY_BUTTONS # terminals have their own fixed buttons


func _radius(button: Array) -> float:
	if _is_custom(button):
		return button[4] * layout.scale_of(button[0])
	if button in ZOOM_BUTTONS:
		return radius_of("MAP")
	return minf(button[4], _terminal_margin() * 0.5 - 3.0)


func _center(button: Array) -> Vector2:
	if button in ZOOM_BUTTONS:
		var map := place_of("MAP")
		var inward := -1.0 if map.x > size.x * 0.5 else 1.0
		return map + button[3] * inward * (radius_of("MAP") * 2.0 + 14.0)
	var at: Vector2 = button[2] * size + button[3] - Vector2(0, button[2].y * _bar_height())
	if _is_custom(button):
		return layout.place(button[0], at, size)
	# Keep beside the terminal's text, never over it.
	var inset := minf(absf(button[3].x), _terminal_margin() - _radius(button) - 2.0)
	return Vector2(size.x - inset if button[2].x > 0.5 else inset, at.y)


## The empty space on each side of a terminal's text. The terminal is twice as
## wide as it is high and fills the game's view; its own border is a tenth of it.
func _terminal_margin() -> float:
	var width := minf(size.x, 2.0 * minf(size.y, size.x / 1.6))
	return (size.x - width) * 0.5 + width * 0.095


func _stick_rest() -> Vector2:
	var at := Vector2(STICK_RADIUS + MARGIN * 2, size.y - STICK_REST_HEIGHT - _bar_height())
	return layout.place(STICK, at, size)


## The game's view is at least 1.6 times as wide as it is high. On squarer
## screens that leaves bars, and its panels sit higher by this much.
func _bar_height() -> float:
	return maxf(size.y - size.x / 1.6, 0.0) * 0.5


func _press(finger: int, at: Vector2) -> void:
	if picker.visible and _pick_finger < 0:
		if picker.point(at):
			_pick_finger = finger
			return
		picker.close()
	var index := _button_at(at)
	if index >= 0:
		_held[finger] = index
		button_pressed.emit()
		if _is_weapon_button(index):
			if _weapon_finger < 0:
				_weapon_finger = finger
				_weapon_code = _buttons[index][1]
				_weapon_since = Time.get_ticks_msec()
			queue_redraw()
			return
		for code: int in _codes(index):
			_hold(code, true)
		queue_redraw()
		return
	if _state != AlephOneEngine.STATE_PLAYING:
		return
	# The stick works anywhere on its own half of the screen; the other half looks.
	if (at.x < size.x * 0.5) == (_stick_rest().x < size.x * 0.5):
		if _stick_finger < 0:
			_stick_finger = finger
			_stick_origin = at
			_stick_at = at
			queue_redraw()
	elif _look_finger < 0:
		_look_finger = finger
		_look_at = at
		_look_since = Time.get_ticks_msec()
		_look_travel = 0.0
		if options.is_on("tap_fire") and _look_since - _tapped_at <= TAP_AGAIN:
			_look_fires = true
			_tap_ends = 0
			_shoot(_tap_codes(at))


func _is_weapon_button(index: int) -> bool:
	return _buttons[index] in PLAY_BUTTONS and _buttons[index][1] in [Scancodes.R, Scancodes.F]


func _codes(index: int) -> Array:
	var code: int = _buttons[index][1]
	return TRIGGERS if code == BOTH_TRIGGERS else [code]


## Holds a key for a moment, for a press that is over already.
func tap_key(code: int) -> void:
	if not _taps.has(code):
		_hold(code, true)
	_taps[code] = Time.get_ticks_msec() + TAP_SHOT


## Several fingers can hold the same key. The last one lets go of it.
func _hold(code: int, on: bool) -> void:
	var count: int = _keys.get(code, 0) + (1 if on else -1)
	_keys[code] = maxi(count, 0)
	if count == (1 if on else 0):
		engine.send_key(code, on)


func _tap_codes(at: Vector2) -> Array:
	return [Scancodes.LEFT_SHIFT if options.is_on("high_taps") and at.y < size.y * HIGH else Scancodes.SPACE]


## Holds these keys for a tap on the screen, instead of the last tap's.
func _shoot(codes: Array) -> void:
	for code: int in codes:
		_hold(code, true)
	for code: int in _shot:
		_hold(code, false)
	_shot = codes


## Aims by turning the phone. Takes radians a second around the screen's axes:
## x to the right, y up.
func tilt(rate: Vector3, delta: float) -> void:
	var turn := Vector2(-rate.y, -rate.x)
	if turn.length() < TILT_NOISE:
		return
	if engine.get_setting("invert_look") > 0:
		turn.y = -turn.y # that is for fingers; tilting is always the way the phone points
	_tilt_rest += turn * rad_to_deg(delta) / DEGREES_PER_STEP * options.value("tilt_speed") / 100.0
	var step := Vector2i(_tilt_rest)
	if step != Vector2i.ZERO:
		_tilt_rest -= Vector2(step)
		engine.send_mouse_motion(Vector2i.ZERO, step)


func _drag(finger: int, at: Vector2, relative: Vector2) -> void:
	if finger == _pick_finger:
		picker.point(at)
	elif finger == _stick_finger:
		_stick_at = at
		_update_stick()
		queue_redraw()
	elif finger == _look_finger or (_held.has(finger) and _buttons[_held[finger]][5]):
		if finger == _look_finger:
			_look_travel += relative.length()
		# The engine takes whole steps; carry the remainder over.
		_look_rest += relative * Vector2(1.0, options.value("look_up") / 100.0) * LOOK_SPEED * engine.get_touch_look_speed()
		var step := Vector2i(_look_rest)
		_look_rest -= Vector2(step)
		engine.send_mouse_motion(Vector2i.ZERO, step)


func _release(finger: int) -> void:
	if finger == _pick_finger:
		_pick_finger = -1
		if finger != _weapon_finger or picker.slid:
			picker.choose()
	elif finger == _weapon_finger and not picker.visible:
		tap_key(_weapon_code)
	if _held.has(finger):
		if not _is_weapon_button(_held[finger]):
			for code: int in _codes(_held[finger]):
				_hold(code, false)
		_held.erase(finger)
	if finger == _weapon_finger:
		_weapon_finger = -1
	if finger == _stick_finger:
		_stick_finger = -1
		_update_stick()
		if options.is_on("lift_use") and _use != AlephOneEngine.USE_NOTHING and not _use_ends:
			_use_ends = Time.get_ticks_msec() + TAP_SHOT
			_hold(Scancodes.TAB, true)
	if finger == _look_finger:
		_look_finger = -1
		var now := Time.get_ticks_msec()
		if _look_fires:
			_look_fires = false
			_shoot([])
		elif options.is_on("tap_fire") and now - _look_since <= TAP_TIME and _look_travel <= TAP_TRAVEL:
			_tapped_at = now
			_tap_ends = now + TAP_SHOT
			_shoot(_tap_codes(_look_at))
	queue_redraw()


func _release_all() -> void:
	_look_fires = false
	_tap_ends = 0
	_shoot([])
	if _use_ends:
		_use_ends = 0
		_hold(Scancodes.TAB, false)
	_tapped_at = -TAP_AGAIN
	_tilt_rest = Vector2.ZERO
	_weapon_finger = -1
	_pick_finger = -1
	picker.close()
	for code: int in _taps:
		_hold(code, false)
	_taps.clear()
	for finger in _held.keys():
		_release(finger)
	_stick_finger = -1
	_look_finger = -1
	if engine:
		_update_stick()


func _update_stick() -> void:
	var pull := Vector2.ZERO
	if _stick_finger >= 0:
		pull = (_stick_at - _stick_origin) / radius_of(STICK)
	engine.set_stick(shape_stick(pull, STICK_DEAD_ZONE))


## Turns how far a stick is pushed into a speed. Stretches the circle to a
## square, so a full diagonal push runs and sidesteps at full speed, as holding
## both keys does.
static func shape_stick(pull: Vector2, dead_zone: float) -> Vector2:
	var strength := clampf(inverse_lerp(dead_zone, 1.0, pull.length()), 0.0, 1.0)
	return pull / maxf(absf(pull.x), absf(pull.y)) * strength if strength > 0.0 else Vector2.ZERO


func _draw() -> void:
	if editor:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.75))
	var font := get_theme_default_font()
	for i in _buttons.size():
		if not _is_shown(i):
			continue
		var button: Array = _buttons[i]
		var at := _center(button)
		var radius := _radius(button)
		var held: bool = i in _held.values() or (editor != null and editor.selected == button[0])
		draw_circle(at, radius, Color(0.1, 0.5, 0.2, 0.55) if held else Color(0, 0, 0, 0.35))
		draw_arc(at, radius, 0, TAU, 48, Color(0.4, 1, 0.5, 0.6), 2.5, true)
		var label := _label(button)
		var font_size := int(radius * (0.42 if label.length() > 1 else 1.0))
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if width > radius * 1.5: # a long word
			font_size = int(font_size * radius * 1.5 / width)
			width = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, at + Vector2(-width * 0.5, font_size * 0.35), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.7, 1, 0.75, 0.9))
	if _state == AlephOneEngine.STATE_MENU and offer_editor and not editor and not _picture:
		var edit := _edit_button()
		draw_rect(edit, Color(0, 0, 0, 0.6))
		draw_rect(edit, Color(0.4, 1, 0.5, 0.6), false, 2.0)
		draw_string(font, edit.position + Vector2(0, 38), "MOVE BUTTONS", HORIZONTAL_ALIGNMENT_CENTER, edit.size.x, 22, Color(0.7, 1, 0.75, 0.9))
	if _state == AlephOneEngine.STATE_PLAYING or editor:
		var stick_radius := radius_of(STICK)
		var origin := _stick_origin if _stick_finger >= 0 else _stick_rest()
		var knob := origin
		if _stick_finger >= 0:
			knob += (_stick_at - _stick_origin).limit_length(stick_radius)
		var chosen := editor != null and editor.selected == STICK
		draw_circle(origin, stick_radius, Color(0.1, 0.5, 0.2, 0.55) if chosen else Color(0, 0, 0, 0.25))
		draw_arc(origin, stick_radius, 0, TAU, 48, Color(0.4, 1, 0.5, 0.5), 2.5, true)
		draw_circle(knob, stick_radius * 0.4, Color(0.4, 1, 0.5, 0.45))
