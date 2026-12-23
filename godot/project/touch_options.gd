class_name TouchOptions
extends RefCounted
## The player's choices for the touch controls. The optional ones start off.

const DEFAULT_PATH := "user://touch.cfg"
const SECTION := "touch"
const DEFAULTS := {
	"tap_fire": 0,
	"auto_fire": 0,
	"tilt": 0,
	"tilt_speed": 100, # percent; at 100 the view turns exactly as far as the phone
}

var path := DEFAULT_PATH
var _values := DEFAULTS.duplicate()


func load_saved() -> void:
	_values = DEFAULTS.duplicate()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for id: String in DEFAULTS:
		var value: Variant = config.get_value(SECTION, id, DEFAULTS[id])
		if value is int:
			_values[id] = clampi(value, 0, 300)


func value(id: String) -> int:
	return _values[id]


func is_on(id: String) -> bool:
	return _values[id] > 0


func change(id: String, to: int) -> void:
	_values[id] = to


func save() -> bool:
	var config := ConfigFile.new()
	for id: String in _values:
		config.set_value(SECTION, id, _values[id])
	return config.save(path) == OK
