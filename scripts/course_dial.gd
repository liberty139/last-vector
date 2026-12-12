extends Control
## Round course dial like a ship's compass card: 0° points right, 90° up, counter-clockwise (the radar's
## convention). Drag anywhere on it to turn the needle; wheel or ←/→ turn it by 1° (Shift: 10°).

signal value_changed(value: float)

const C_RING := Color(0.25, 0.82, 1.0, 0.45)
const C_TICK := Color(0.55, 0.68, 0.8)
const C_NEEDLE := Color(1.0, 0.75, 0.3)
const C_LOCK := Color(0.3, 1.0, 0.6)

var num_font: Font
var editable := true:
	set(v):
		editable = v
		queue_redraw()
var value := 0.0:
	set(v):
		value = fposmod(roundf(v), 360.0)
		queue_redraw()
var has_value := false   # the needle is hidden until the course is set

var _dragging := false
var _hover := false


func _ready() -> void:
	custom_minimum_size = Vector2(176, 176)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void: _hover = true; queue_redraw())
	mouse_exited.connect(func() -> void: _hover = false; queue_redraw())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func set_value_no_signal(v: float) -> void:
	has_value = true
	value = v


func clear() -> void:
	has_value = false
	queue_redraw()


func _set_from_user(v: float) -> void:
	var nv := fposmod(roundf(v), 360.0)
	if not has_value or not is_equal_approx(nv, value):
		has_value = true
		value = nv
		value_changed.emit(value)


func _center() -> Vector2:
	return size / 2.0


func _radius() -> float:
	return minf(size.x, size.y) / 2.0 - 4.0


func _angle_at(p: Vector2) -> float:
	var d := p - _center()
	return rad_to_deg(atan2(-d.y, d.x))


func _gui_input(event: InputEvent) -> void:
	if not editable:
		return
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				grab_focus()
				_set_from_user(_angle_at(mb.position))
			accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var k := 10.0 if mb.shift_pressed else 1.0
			_set_from_user(value + (k if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -k))
			accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm and _dragging:
		_set_from_user(_angle_at(mm.position))
		accept_event()
		return
	var key := event as InputEventKey
	if key and key.pressed:
		var k := 10.0 if key.shift_pressed else 1.0
		if key.keycode == KEY_RIGHT or key.keycode == KEY_UP:
			_set_from_user(value + k)
			accept_event()
		elif key.keycode == KEY_LEFT or key.keycode == KEY_DOWN:
			_set_from_user(value - k)
			accept_event()


func _dir(deg: float) -> Vector2:
	return Vector2(cos(deg_to_rad(deg)), -sin(deg_to_rad(deg)))


func _draw() -> void:
	var font := num_font if num_font else get_theme_default_font()
	var c := _center()
	var r := _radius()
	var lock := not editable
	draw_circle(c, r, Color(0.02, 0.04, 0.07, 0.92))
	draw_arc(c, r, 0.0, TAU, 72, Color(C_RING, 0.9 if (has_focus() or _hover) and editable else 0.55), 2.0, true)
	draw_arc(c, r * 0.62, 0.0, TAU, 64, Color(C_RING, 0.25), 1.0, true)
	# ticks: every 5°, longer every 10°, labelled every 30° (main axes larger)
	for d in range(0, 360, 5):
		var u := _dir(float(d))
		var big := d % 30 == 0
		var l := 12.0 if big else (7.0 if d % 10 == 0 else 4.0)
		draw_line(c + u * (r - 2.0), c + u * (r - 2.0 - l), Color(C_TICK, 0.95 if big else 0.45), 1.5 if big else 1.0)
		if big:
			var axis := d % 90 == 0
			var t := str(d)
			var fs := 13 if axis else 10
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var p := c + u * (r - 26.0) + Vector2(-w / 2.0, fs * 0.38)
			draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9) if axis else Color(C_TICK, 0.85))
	# axis arrows (same as the radar's x and y)
	draw_string(font, c + Vector2(r * 0.34, -4), "x", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(C_TICK, 0.6))
	draw_string(font, c + Vector2(4, -r * 0.34), "y", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(C_TICK, 0.6))
	draw_line(c - Vector2(r * 0.5, 0), c + Vector2(r * 0.5, 0), Color(C_TICK, 0.18), 1.0)
	draw_line(c - Vector2(0, r * 0.5), c + Vector2(0, r * 0.5), Color(C_TICK, 0.18), 1.0)
	if has_value:
		var col := C_LOCK if lock else C_NEEDLE
		var u := _dir(value)
		var tip := c + u * (r - 16.0)
		if editable:
			for i in 3:
				draw_line(c, tip, Color(col, 0.12 - i * 0.03), 8.0 + i * 5.0)
		draw_line(c - u * 12.0, tip, col, 3.0, true)
		var side := Vector2(-u.y, u.x)
		draw_colored_polygon(PackedVector2Array([tip + u * 10.0, tip + side * 6.0, tip - side * 6.0]), col)
		draw_arc(c, r * 0.3, deg_to_rad(-value), 0.0, 24, Color(col, 0.5), 1.5, true)  # sweep from 0°
	draw_circle(c, 5.0, Color(0.85, 0.95, 1.0))
	var txt := ("%d°" % int(value)) if has_value else "— °"
	var w2 := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	draw_string(font, c + Vector2(-w2 / 2.0, r * 0.42), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1) if editable else C_LOCK)
