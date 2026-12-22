extends Node
## Runs timed steps against the engine, for automated checks. Used with
##   --steps="6 shot C:/x/title.png;7 tap 40;9 down 26;11 up 26;12 quit"
## Each step is: <seconds> <command> [arguments]
##   shot <png>     save the engine's frame     window <png>  save the whole window
##   tap|down|up <SDL scancode>                 click <x> <y> in engine pixels
##   move <dx> <dy> relative mouse motion       quit

var engine: AlephOneEngine
var steps: PackedStringArray
var _time := 0.0
var _frames := 0
var _serial_frames := 0
var _peak := -200.0


func count_frame() -> void:
	_serial_frames += 1


func _process(delta: float) -> void:
	_time += delta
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
	print("[%.1fs] %s | engine frames %d, host frames %d, size %s, audio peak %.1f dB" % [
		_time, " ".join(parts.slice(1)), _serial_frames, _frames, engine.get_frame_size(), _peak])
	_peak = -200.0
	match parts[1]:
		"shot":
			var texture := engine.get_texture()
			if texture:
				texture.get_image().save_png(parts[2])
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
		"quit":
			get_tree().quit()
