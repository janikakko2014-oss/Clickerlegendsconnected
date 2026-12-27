extends Control
class_name MobileJoystick

var vector := Vector2.ZERO
var active := false
var finger := -1
var knob := Vector2.ZERO
var radius := 62.0

func _ready() -> void:
	custom_minimum_size = Vector2(150, 150)
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process_input(true)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var local_pos := _to_local_position(event.position)
		if event.pressed:
			if finger == -1 and get_global_rect().has_point(event.position):
				active = true
				finger = event.index
				_update_stick(local_pos)
				get_viewport().set_input_as_handled()
		elif event.index == finger:
			_release_stick()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and active and event.index == finger:
		_update_stick(_to_local_position(event.position))
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and finger == -1 and get_global_rect().has_point(event.position):
			active = true
			finger = -2
			_update_stick(_to_local_position(event.position))
			get_viewport().set_input_as_handled()
		elif not event.pressed and finger == -2:
			_release_stick()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and active and finger == -2:
		_update_stick(_to_local_position(event.position))
		get_viewport().set_input_as_handled()

func _to_local_position(viewport_position: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_position

func _release_stick() -> void:
	active = false
	finger = -1
	vector = Vector2.ZERO
	knob = Vector2.ZERO
	queue_redraw()

func _update_stick(pos: Vector2) -> void:
	var center := size * 0.5
	knob = (pos - center).limit_length(radius)
	vector = Vector2(knob.x / radius, -knob.y / radius)
	if vector.length() < 0.12:
		vector = Vector2.ZERO
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, radius, Color(0.05, 0.08, 0.13, 0.48))
	draw_arc(center, radius, 0, TAU, 48, Color(0.8, 0.9, 1, 0.72), 3.0)
	draw_circle(center + knob, 31.0, Color(0.25, 0.72, 1, 0.92))
	draw_arc(center + knob, 31.0, 0, TAU, 32, Color(1, 1, 1, 0.95), 2.0)
