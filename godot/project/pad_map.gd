class_name PadMap
extends RefCounted
## Which button of a game controller does what while playing. Every action
## always keeps at least one button.

const RT := 100 # the triggers are axes; these stand for them among the buttons
const LT := 101
const DEFAULT_PATH := "user://controller.cfg"
const SECTION := "buttons"
const ACTIONS := { # id: [name, keys]
	"fire": ["Fire", [Scancodes.SPACE]],
	"alt": ["Second trigger", [Scancodes.LEFT_SHIFT]],
	"both": ["Both triggers", [Scancodes.SPACE, Scancodes.LEFT_SHIFT]],
	"use": ["Use", [Scancodes.TAB]],
	"next": ["Next weapon", [Scancodes.R]],
	"prev": ["Previous weapon", [Scancodes.F]],
	"map": ["Map", [Scancodes.M]],
	"zoom_in": ["Zoom in", [Scancodes.EQUALS]],
	"zoom_out": ["Zoom out", [Scancodes.MINUS]],
	"pause": ["Pause", [Scancodes.ESCAPE]],
}
const DEFAULTS := {
	RT: "fire", LT: "alt", JOY_BUTTON_RIGHT_SHOULDER: "both", JOY_BUTTON_A: "use",
	JOY_BUTTON_B: "next", JOY_BUTTON_DPAD_RIGHT: "next", JOY_BUTTON_Y: "prev", JOY_BUTTON_DPAD_LEFT: "prev",
	JOY_BUTTON_X: "map", JOY_BUTTON_BACK: "map", JOY_BUTTON_DPAD_UP: "zoom_in", JOY_BUTTON_DPAD_DOWN: "zoom_out",
	JOY_BUTTON_START: "pause",
}
const NAMES := {
	RT: "RT", LT: "LT", JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Select", JOY_BUTTON_START: "Start", JOY_BUTTON_GUIDE: "Home",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "Left stick press", JOY_BUTTON_RIGHT_STICK: "Right stick press",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}

var path := DEFAULT_PATH
var _actions := DEFAULTS.duplicate() # button -> action


func load_saved() -> void:
	_actions = DEFAULTS.duplicate()
	var config := ConfigFile.new()
	if config.load(path) != OK or not config.has_section(SECTION):
		return
	var found := {}
	for key in config.get_section_keys(SECTION):
		var action: Variant = config.get_value(SECTION, key)
		if key.is_valid_int() and action is String and ACTIONS.has(action):
			found[int(key)] = action
	if ACTIONS.keys().all(func(action: String) -> bool: return action in found.values()):
		_actions = found # otherwise the file is damaged


func save() -> bool:
	var config := ConfigFile.new()
	for button: int in _actions:
		config.set_value(SECTION, str(button), _actions[button])
	return config.save(path) == OK


func reset() -> void:
	_actions = DEFAULTS.duplicate()


func action_of(button: int) -> String:
	return _actions.get(button, "")


func keys_of(button: int) -> Array:
	return ACTIONS[_actions[button]][1] if _actions.has(button) else []


func buttons_of(action: String) -> Array:
	return _actions.keys().filter(func(button: int) -> bool: return _actions[button] == action)


func describe(action: String) -> String:
	return " or ".join(buttons_of(action).map(func(button: int) -> String: return NAMES.get(button, "Button %d" % button)))


## Gives an action another button, in place of its first one. What the button
## did before moves to that one if it would be left without any.
func assign(action: String, button: int) -> void:
	var before := action_of(button)
	if before == action:
		return
	var replaced: int = buttons_of(action)[0]
	_actions.erase(replaced)
	_actions[button] = action
	if before and buttons_of(before).is_empty():
		_actions[replaced] = before
