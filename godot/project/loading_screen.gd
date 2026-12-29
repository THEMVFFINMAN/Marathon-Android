class_name LoadingScreen
extends Control
## The boot picture, kept up until the game shows its own first one. It is laid
## out as Godot lays out the boot splash (stretch mode "Keep"), so there is no
## jump between the two. A bar appears only while files are being unpacked.

const PICTURE := preload("res://ui/boot.png")
const FADE := 0.3 # seconds
const BAR := Rect2(0.36, 0.9, 0.28, 0.006) # as parts of the picture
const BAR_COLOR := Color(0.2, 0.55, 0.95)

var _progress := 0.0
var _leaving := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## From 0 to 1.
func show_progress(part: float) -> void:
	_progress = clampf(part, 0.0, 1.0)
	queue_redraw()


func leave() -> void:
	if _leaving:
		return
	_leaving = true
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE)
	tween.tween_callback(queue_free)


## Where the picture goes: as large as fits, in the middle.
func picture_rect() -> Rect2:
	var full := PICTURE.get_size()
	var shown := full * minf(size.x / full.x, size.y / full.y)
	return Rect2((size - shown) * 0.5, shown)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	var picture := picture_rect()
	draw_texture_rect(PICTURE, picture, false)
	if _progress <= 0.0:
		return
	var bar := Rect2(picture.position + BAR.position * picture.size, BAR.size * picture.size)
	draw_rect(bar, Color(BAR_COLOR, 0.25))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _progress, bar.size.y)), BAR_COLOR)
