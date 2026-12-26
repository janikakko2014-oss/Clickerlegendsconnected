extends Control
class_name MobileJoystick

var vector := Vector2.ZERO
var active := false
var finger := -1
var knob := Vector2.ZERO
var radius := 64.0

func _ready() -> void:
	custom_minimum_size = Vector2(150, 150)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not active:
			active = true
			finger = event.index
			_update_stick(event.position)
		elif not event.pressed and event.index == finger:
			active = false
			finger = -1
			vector = Vector2.ZERO
			knob = Vector2.ZERO
			queue_redraw()
	elif event is InputEventScreenDrag and active and event.index == finger:
		_update_stick(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		active = event.pressed
		if active:
			_update_stick(event.position)
		else:
			vector = Vector2.ZERO
			knob = Vector2.ZERO
			queue_redraw()
	elif event is InputEventMouseMotion and active:
		_update_stick(event.position)

func _update_stick(pos: Vector2) -> void:
	var center := size * 0.5
	var delta := pos - center
	knob = delta.limit_length(radius)
	vector = Vector2(knob.x / radius, -knob.y / radius)
	if vector.length() < 0.16:
		vector = Vector2.ZERO
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, radius, Color(0.05, 0.08, 0.13, 0.38))
	draw_arc(center, radius, 0, TAU, 48, Color(0.8, 0.9, 1, 0.6), 3.0)
	draw_circle(center + knob, 31.0, Color(0.25, 0.72, 1, 0.82))
	draw_arc(center + knob, 31.0, 0, TAU, 32, Color(1, 1, 1, 0.9), 2.0)
