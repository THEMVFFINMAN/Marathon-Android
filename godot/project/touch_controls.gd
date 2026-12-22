class_name TouchControls
extends Control
## On-screen controls: a floating stick on the left, drag to look on the right,
## and buttons. Hidden in menus, where a touch acts as a mouse click. The stick
## sets a speed: a light push walks slowly and a full push runs. It must never
## press the run key, which Marathon treats as "use" when tapped twice.

const STICK_RADIUS := 95.0
const STICK_DEAD_ZONE := 0.15
const LOOK_SPEED := 1.1
const MARGIN := 24.0
const STICK_REST_HEIGHT := 330.0

var engine: AlephOneEngine
var enabled := true:
	set(value):
		enabled = value
		visible = value
		_release_all()

## Buttons: label, scancode, anchor in the window (0..1), offset, radius, look.
## Dragging a "look" button also aims, so one thumb can fire and turn.
## The bottom corners are left clear for the game's own radar and weapon panels.
const PLAY_BUTTONS := [
	["FIRE", Scancodes.SPACE, Vector2(1, 1), Vector2(-115, -255), 70.0, true],
	["ALT", Scancodes.LEFT_SHIFT, Vector2(1, 1), Vector2(-262, -222), 48.0, true],
	["USE", Scancodes.TAB, Vector2(1, 1), Vector2(-85, -395), 48.0, false],
	["NEXT", Scancodes.R, Vector2(1, 0), Vector2(-60, 170), 38.0, false],
	["PREV", Scancodes.F, Vector2(1, 0), Vector2(-150, 170), 38.0, false],
	["MAP", Scancodes.M, Vector2(1, 0), Vector2(-60, 60), 38.0, false],
	["MENU", Scancodes.ESCAPE, Vector2(0, 0), Vector2(60, 60), 38.0, false],
]
const TERMINAL_BUTTONS := [
	["NEXT", Scancodes.SPACE, Vector2(1, 1), Vector2(-105, -150), 70.0, false],
	["BACK", Scancodes.UP, Vector2(0, 1), Vector2(105, -150), 60.0, false],
	["EXIT", Scancodes.ESCAPE, Vector2(1, 0), Vector2(-60, 60), 42.0, false],
]

var _state := AlephOneEngine.STATE_MENU
var _buttons := []
var _held := {} # finger -> index in _buttons
var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _stick_at := Vector2.ZERO
var _look_finger := -1
var _look_rest := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	var state := engine.get_state() if engine.is_running() else AlephOneEngine.STATE_MENU
	if state == _state:
		return
	_release_all()
	_state = state
	_buttons = {
		AlephOneEngine.STATE_PLAYING: PLAY_BUTTONS,
		AlephOneEngine.STATE_TERMINAL: TERMINAL_BUTTONS,
	}.get(state, [])
	# In menus a touch is a mouse click; in the game it must not also fire.
	Input.emulate_mouse_from_touch = state == AlephOneEngine.STATE_MENU
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_all()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not enabled or _state == AlephOneEngine.STATE_MENU:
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


func _center(button: Array) -> Vector2:
	return button[2] * size + button[3] - Vector2(0, button[2].y * _bar_height())


## The game's view is at least 1.6 times as wide as it is high. On squarer
## screens that leaves bars, and its panels sit higher by this much.
func _bar_height() -> float:
	return maxf(size.y - size.x / 1.6, 0.0) * 0.5


func _press(finger: int, at: Vector2) -> void:
	for i in _buttons.size():
		if at.distance_to(_center(_buttons[i])) <= _buttons[i][4] * 1.15:
			_held[finger] = i
			engine.send_key(_buttons[i][1], true)
			queue_redraw()
			return
	if _state != AlephOneEngine.STATE_PLAYING:
		return
	if at.x < size.x * 0.5:
		if _stick_finger < 0:
			_stick_finger = finger
			_stick_origin = at
			_stick_at = at
			queue_redraw()
	elif _look_finger < 0:
		_look_finger = finger


func _drag(finger: int, at: Vector2, relative: Vector2) -> void:
	if finger == _stick_finger:
		_stick_at = at
		_update_stick()
		queue_redraw()
	elif finger == _look_finger or (_held.has(finger) and _buttons[_held[finger]][5]):
		# The engine takes whole steps; carry the remainder over.
		_look_rest += relative * LOOK_SPEED
		var step := Vector2i(_look_rest)
		_look_rest -= Vector2(step)
		engine.send_mouse_motion(Vector2i.ZERO, step)


func _release(finger: int) -> void:
	if _held.has(finger):
		engine.send_key(_buttons[_held[finger]][1], false)
		_held.erase(finger)
	if finger == _stick_finger:
		_stick_finger = -1
		_update_stick()
	if finger == _look_finger:
		_look_finger = -1
	queue_redraw()


func _release_all() -> void:
	for finger in _held.keys():
		_release(finger)
	_stick_finger = -1
	_look_finger = -1
	if engine:
		_update_stick()


func _update_stick() -> void:
	var pull := Vector2.ZERO
	if _stick_finger >= 0:
		pull = (_stick_at - _stick_origin) / STICK_RADIUS
	var strength := clampf(inverse_lerp(STICK_DEAD_ZONE, 1.0, pull.length()), 0.0, 1.0)
	# Stretch the circle to a square, so a full diagonal push runs and sidesteps
	# at full speed, as holding both keys does.
	var longest := maxf(absf(pull.x), absf(pull.y))
	engine.set_stick(pull / longest * strength if strength > 0.0 else Vector2.ZERO)


func _draw() -> void:
	var font := get_theme_default_font()
	for i in _buttons.size():
		var button: Array = _buttons[i]
		var at := _center(button)
		var radius: float = button[4]
		var held := i in _held.values()
		draw_circle(at, radius, Color(0.1, 0.5, 0.2, 0.55) if held else Color(0, 0, 0, 0.35))
		draw_arc(at, radius, 0, TAU, 48, Color(0.4, 1, 0.5, 0.6), 2.5, true)
		var font_size := int(radius * 0.42)
		var width := font.get_string_size(button[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, at + Vector2(-width * 0.5, font_size * 0.35), button[0],
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.7, 1, 0.75, 0.9))
	if _state == AlephOneEngine.STATE_PLAYING:
		var origin := _stick_origin if _stick_finger >= 0 else Vector2(STICK_RADIUS + MARGIN * 2, size.y - STICK_REST_HEIGHT - _bar_height())
		var knob := origin
		if _stick_finger >= 0:
			knob += (_stick_at - _stick_origin).limit_length(STICK_RADIUS)
		draw_circle(origin, STICK_RADIUS, Color(0, 0, 0, 0.25))
		draw_arc(origin, STICK_RADIUS, 0, TAU, 48, Color(0.4, 1, 0.5, 0.5), 2.5, true)
		draw_circle(knob, 38, Color(0.4, 1, 0.5, 0.45))
