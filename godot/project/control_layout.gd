class_name ControlLayout
extends RefCounted
## Where the player has put the touch controls. Anything not moved or resized
## stays at its default. Places are fractions of the screen, so they carry over
## to other screen sizes.

const DEFAULT_PATH := "user://controls.cfg"
const SMALLEST := 0.6
const LARGEST := 2.0

var path := DEFAULT_PATH
var _places := {} # name -> Vector2
var _scales := {} # name -> float


func load_saved() -> void:
	clear()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for id in config.get_sections():
		var place: Variant = config.get_value(id, "place", false)
		if place is Vector2 and place.is_finite():
			_places[id] = place.clamp(Vector2.ZERO, Vector2.ONE)
		var factor: Variant = config.get_value(id, "scale", false)
		if factor is float and is_finite(factor):
			_scales[id] = clampf(factor, SMALLEST, LARGEST)


func save() -> bool:
	var config := ConfigFile.new()
	for id in _places:
		config.set_value(id, "place", _places[id])
	for id in _scales:
		config.set_value(id, "scale", _scales[id])
	return config.save(path) == OK


func clear() -> void:
	_places.clear()
	_scales.clear()


func is_default() -> bool:
	return _places.is_empty() and _scales.is_empty()


func copy() -> Array:
	return [_places.duplicate(), _scales.duplicate()]


func restore(saved: Array) -> void:
	_places = saved[0].duplicate()
	_scales = saved[1].duplicate()


func place(id: String, default: Vector2, screen: Vector2) -> Vector2:
	return _places[id] * screen if _places.has(id) else default


func scale_of(id: String) -> float:
	return _scales.get(id, 1.0)


## Keeps the whole control on the screen, so that none can be lost.
func move(id: String, at: Vector2, radius: float, screen: Vector2) -> void:
	var edge := Vector2.ONE * radius
	_places[id] = at.clamp(edge, (screen - edge).max(edge)) / screen


func resize(id: String, factor: float) -> void:
	_scales[id] = clampf(factor, SMALLEST, LARGEST)
