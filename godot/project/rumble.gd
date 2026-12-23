class_name Rumble
extends Node
## Short buzzes of the phone, or of the controller while that is in use.

const PRESS := 12 # milliseconds
const EVERY := 60 # milliseconds between two buzzes, so that they stay distinct

var engine: AlephOneEngine
var touch: TouchControls
var log_buzzes := false # for automated checks
var _next := 0


func _ready() -> void:
	touch.button_pressed.connect(func() -> void: _buzz(PRESS, 0.3))


func _process(_delta: float) -> void:
	var feel: Vector2i = engine.take_feel() # asked for even when off, so that none pile up
	if feel.y > 0: # strength lost; a full shield is 150
		_buzz(clampi(80 + feel.y * 3, 80, 300), clampf(0.4 + feel.y / 60.0, 0.4, 1.0))
	elif feel.x > 0:
		_buzz(25, 0.45)


func _buzz(milliseconds: int, strength: float) -> void:
	if not touch.options.is_on("vibration") or not (touch.enabled or touch.pad_in_use):
		return
	var now := Time.get_ticks_msec()
	if now < _next:
		return
	_next = now + milliseconds + EVERY
	if log_buzzes:
		print("BUZZ %d ms, %.2f, %s" % [milliseconds, strength, "controller" if touch.pad_in_use else "phone"])
	if touch.pad_in_use:
		# Motors in a controller take a moment to start turning.
		Input.start_joy_vibration(touch.pad_device, strength * 0.7, strength if milliseconds > 50 else strength * 0.4,
				maxf(milliseconds / 1000.0, 0.06))
	elif OS.has_feature("mobile"):
		Input.vibrate_handheld(milliseconds, strength)
