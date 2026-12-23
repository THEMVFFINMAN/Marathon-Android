class_name GamePad
extends Node
## Plays with a game controller. The engine's own support stays off, because it
## needs SDL to see the controller, which it cannot do inside Godot on Android.

signal taken_up # the first input from a controller
signal put_down # it was unplugged

const DEAD_ZONE := 0.2
const TRIGGER_ON := 0.35
const TURN_SPEED := 210.0 # degrees a second with the stick right over, at 100% look speed
const TILT_SPEED := 120.0 # the same for up and down
const REPEAT_AFTER := 0.4 # seconds until a held direction repeats in menus
const REPEAT_EVERY := 0.1
const RT := 100 # the triggers are axes; these stand for them among the buttons
const LT := 101

const PLAY_KEYS := {
	RT: [Scancodes.SPACE],
	LT: [Scancodes.LEFT_SHIFT],
	JOY_BUTTON_RIGHT_SHOULDER: [Scancodes.SPACE, Scancodes.LEFT_SHIFT],
	JOY_BUTTON_A: [Scancodes.TAB],
	JOY_BUTTON_B: [Scancodes.R],
	JOY_BUTTON_Y: [Scancodes.F],
	JOY_BUTTON_DPAD_RIGHT: [Scancodes.R],
	JOY_BUTTON_DPAD_LEFT: [Scancodes.F],
	JOY_BUTTON_X: [Scancodes.M],
	JOY_BUTTON_BACK: [Scancodes.M],
	JOY_BUTTON_DPAD_UP: [Scancodes.EQUALS],
	JOY_BUTTON_DPAD_DOWN: [Scancodes.MINUS],
	JOY_BUTTON_START: [Scancodes.ESCAPE],
}
const TERMINAL_KEYS := {
	RT: [Scancodes.SPACE],
	JOY_BUTTON_A: [Scancodes.SPACE],
	JOY_BUTTON_DPAD_DOWN: [Scancodes.SPACE],
	JOY_BUTTON_DPAD_RIGHT: [Scancodes.SPACE],
	JOY_BUTTON_DPAD_UP: [Scancodes.UP],
	JOY_BUTTON_DPAD_LEFT: [Scancodes.UP],
	JOY_BUTTON_B: [Scancodes.ESCAPE],
	JOY_BUTTON_START: [Scancodes.ESCAPE],
}
const DIALOG_KEYS := { # the engine's own menus, and chapter pictures
	JOY_BUTTON_A: [Scancodes.ENTER],
	JOY_BUTTON_START: [Scancodes.ENTER],
	JOY_BUTTON_B: [Scancodes.ESCAPE],
	JOY_BUTTON_DPAD_UP: [Scancodes.UP],
	JOY_BUTTON_DPAD_DOWN: [Scancodes.DOWN],
	JOY_BUTTON_DPAD_LEFT: [Scancodes.LEFT],
	JOY_BUTTON_DPAD_RIGHT: [Scancodes.RIGHT],
}

const WAYS := {
	JOY_BUTTON_DPAD_UP: Vector2i.UP,
	JOY_BUTTON_DPAD_DOWN: Vector2i.DOWN,
	JOY_BUTTON_DPAD_LEFT: Vector2i.LEFT,
	JOY_BUTTON_DPAD_RIGHT: Vector2i.RIGHT,
}

var engine: AlephOneEngine
var touch: TouchControls
var menus: GameMenus # null with the engine's own menus

var _down := {} # button -> true
var _held := {} # button -> the scancodes it is holding
var _move := Vector2.ZERO
var _look := Vector2.ZERO
var _look_rest := Vector2.ZERO
var _moving := false
var _state := -1
var _way := Vector2i.ZERO # the direction held in a menu
var _repeat_in := 0.0


func _ready() -> void:
	Input.joy_connection_changed.connect(func(_device: int, connected: bool) -> void:
		if not connected and touch.pad_in_use and Input.get_connected_joypads().is_empty():
			release()
			put_down.emit())


## Lets go of everything, for when the player takes up something else.
func release() -> void:
	touch.pad_in_use = false
	_move = Vector2.ZERO
	_look = Vector2.ZERO
	_down.clear()
	_let_go()


func _let_go() -> void:
	for button: int in _held.keys():
		_set_keys(button, false, {})
	if _moving:
		_moving = false
		engine.set_stick(Vector2.ZERO)
	_look_rest = Vector2.ZERO


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and engine:
		_move = Vector2.ZERO
		_look = Vector2.ZERO
		_down.clear()
		_let_go()


func _input(event: InputEvent) -> void:
	if not engine.is_running():
		return
	if event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		_press(event.button_index, event.pressed)
	elif event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
		match event.axis:
			JOY_AXIS_LEFT_X: _move.x = event.axis_value
			JOY_AXIS_LEFT_Y: _move.y = event.axis_value
			JOY_AXIS_RIGHT_X: _look.x = event.axis_value
			JOY_AXIS_RIGHT_Y: _look.y = event.axis_value
			JOY_AXIS_TRIGGER_RIGHT: _press(RT, event.axis_value > TRIGGER_ON)
			JOY_AXIS_TRIGGER_LEFT: _press(LT, event.axis_value > TRIGGER_ON)
		if absf(event.axis_value) > 0.5: # a stick at rest is never quite still
			_take_up()


func _take_up() -> void:
	if not touch.pad_in_use and not touch.editor:
		taken_up.emit()
		touch.pad_in_use = true


func _press(button: int, pressed: bool) -> void:
	if pressed == _down.has(button):
		return
	if pressed:
		_down[button] = true
		_take_up()
	else:
		_down.erase(button)
	if touch.editor:
		return
	if menus and menus.visible:
		if pressed and button in [JOY_BUTTON_A, RT]:
			menus.pad_press()
		elif pressed and button in [JOY_BUTTON_B, JOY_BUTTON_START]:
			menus.back()
		elif pressed and button in WAYS: # at once: a quick press can be over before _process
			_way = WAYS[button]
			_repeat_in = REPEAT_AFTER
			menus.pad_move(_way)
		return
	_set_keys(button, pressed, {
		AlephOneEngine.STATE_PLAYING: PLAY_KEYS,
		AlephOneEngine.STATE_TERMINAL: TERMINAL_KEYS,
	}.get(engine.get_state(), DIALOG_KEYS))


## A key stays down while any button holds it.
func _set_keys(button: int, pressed: bool, map: Dictionary) -> void:
	var codes: Array = map.get(button, []) if pressed else _held.get(button, [])
	_held.erase(button)
	for code: int in codes:
		if not _held.values().any(func(others: Array) -> bool: return code in others):
			engine.send_key(code, pressed)
	if pressed and codes:
		_held[button] = codes


func _process(delta: float) -> void:
	if not touch.pad_in_use or not engine.is_running():
		return
	var state := engine.get_state()
	var in_menu := menus != null and menus.visible
	var now := 100 if in_menu else state
	if now != _state:
		_state = now
		_let_go() # what a button did before it does no longer
	if in_menu:
		_steer_menu(delta)
	elif state == AlephOneEngine.STATE_PLAYING:
		var speed := TouchControls.shape_stick(_move.limit_length(), DEAD_ZONE)
		if speed != Vector2.ZERO or _moving:
			_moving = speed != Vector2.ZERO
			engine.set_stick(speed)
		_turn(delta)


func _turn(delta: float) -> void:
	var push := clampf(inverse_lerp(DEAD_ZONE, 1.0, _look.length()), 0.0, 1.0)
	if push <= 0.0:
		return
	# Squared, so that a light push aims finely.
	var rate := _look.normalized() * push * push * engine.get_touch_look_speed()
	rate *= Vector2(TURN_SPEED, TILT_SPEED * touch.options.value("look_up") / 100.0)
	_look_rest += rate * delta / TouchControls.DEGREES_PER_STEP
	var step := Vector2i(_look_rest)
	if step != Vector2i.ZERO:
		_look_rest -= Vector2(step)
		engine.send_mouse_motion(Vector2i.ZERO, step)


func _steer_menu(delta: float) -> void:
	var way := Vector2i.ZERO
	for button: int in WAYS:
		if _down.has(button) and (way == Vector2i.ZERO or WAYS[button] == _way):
			way = WAYS[button]
	if way == Vector2i.ZERO and _move.length() > 0.6:
		way = Vector2i(int(signf(_move.x)), 0) if absf(_move.x) > absf(_move.y) else Vector2i(0, int(signf(_move.y)))
	if way != _way:
		_way = way
		_repeat_in = REPEAT_AFTER
	else:
		_repeat_in -= delta
		if _repeat_in > 0.0:
			return
		_repeat_in = REPEAT_EVERY
	if way != Vector2i.ZERO:
		menus.pad_move(way)
