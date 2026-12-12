extends Control
## Scale slider in the style of a lab instrument: ticks with numbers, a marked zero, the negative side
## tinted amber and the positive side cyan, a glowing knob and the current value in a bubble above it.
## Drag with the mouse; wheel or ←/→ change the value by one fine step (Shift: ten steps).

signal value_changed(value: float)

const C_BG := Color(0.02, 0.04, 0.07, 0.9)
const C_LINE := Color(0.25, 0.82, 1.0, 0.35)
const C_TICK := Color(0.55, 0.68, 0.8, 0.8)
const C_POS := Color(0.25, 0.82, 1.0)
const C_NEG := Color(1.0, 0.68, 0.3)
const C_LOCK := Color(0.3, 1.0, 0.6)

var min_value := -10.0
var max_value := 10.0
var step := 0.01          # fine step (wheel, keys); also the rounding of the value
var drag_step := 0.05     # rounding while dragging, so the bubble does not flicker
var major := 5.0          # labelled ticks
var minor := 1.0
var decimals := 2
var unit := "м/с"
var num_font: Font
var editable := true:
	set(v):
		editable = v
		queue_redraw()
var value := 0.0:
	set(v):
		value = clampf(snappedf(v, step), min_value, max_value)
		queue_redraw()

var _dragging := false
var _hover := false
var _t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(240, 66)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void: _hover = true; queue_redraw())
	mouse_exited.connect(func() -> void: _hover = false; queue_redraw())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func _process(delta: float) -> void:
	if _dragging or has_focus():
		_t += delta
		queue_redraw()


func set_value_no_signal(v: float) -> void:
	value = v


func _set_from_user(v: float, snap: float) -> void:
	var nv := clampf(snappedf(v, snap), min_value, max_value)
	if not is_equal_approx(nv, value):
		value = nv
		value_changed.emit(value)


func _track() -> Rect2:
	return Rect2(18.0, size.y - 34.0, size.x - 36.0, 6.0)


func _x_of(v: float) -> float:
	var r := _track()
	return r.position.x + (v - min_value) / (max_value - min_value) * r.size.x


func _v_of(x: float) -> float:
	var r := _track()
	return min_value + clampf((x - r.position.x) / r.size.x, 0.0, 1.0) * (max_value - min_value)


func _gui_input(event: InputEvent) -> void:
	if not editable:
		return
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				grab_focus()
				_set_from_user(_v_of(mb.position.x), drag_step)
			queue_redraw()
			accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var k := 10.0 if mb.shift_pressed else 1.0
			_set_from_user(value + (step * k if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -step * k), step)
			accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm and _dragging:
		_set_from_user(_v_of(mm.position.x), drag_step)
		accept_event()
		return
	var key := event as InputEventKey
	if key and key.pressed:
		var k := 10.0 if key.shift_pressed else 1.0
		if key.keycode == KEY_RIGHT or key.keycode == KEY_UP:
			_set_from_user(value + step * k, step)
			accept_event()
		elif key.keycode == KEY_LEFT or key.keycode == KEY_DOWN:
			_set_from_user(value - step * k, step)
			accept_event()


func _fmt(v: float) -> String:
	var s := (("%." + str(decimals) + "f") % absf(v)).replace(".", ",")
	if v < -0.0000001:
		return "−" + s
	if v > 0.0000001 and min_value < 0.0:
		return "+" + s
	return s


func _draw() -> void:
	var font := num_font if num_font else get_theme_default_font()
	var r := _track()
	var lock := not editable
	draw_rect(Rect2(Vector2.ZERO, size), C_BG, true)
	draw_rect(Rect2(Vector2.ZERO, size), Color(C_LINE, 0.5 if (has_focus() or _hover) and editable else 0.25), false, 1.0)
	# tinted halves: negative amber, positive cyan
	var zx := _x_of(clampf(0.0, min_value, max_value))
	if min_value < 0.0:
		draw_rect(Rect2(r.position.x, r.position.y, zx - r.position.x, r.size.y), Color(C_NEG, 0.16))
		draw_string(font, Vector2(r.position.x - 12, r.position.y + 6), "−", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(C_NEG, 0.8))
	draw_rect(Rect2(zx, r.position.y, r.end.x - zx, r.size.y), Color(C_POS, 0.12))
	if min_value < 0.0:
		draw_string(font, Vector2(r.end.x + 4, r.position.y + 6), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(C_POS, 0.8))
	# filled part from zero to the value
	var vx := _x_of(value)
	var fill_c := C_LOCK if lock else (C_NEG if value < 0.0 else C_POS)
	draw_rect(Rect2(minf(zx, vx), r.position.y, absf(vx - zx), r.size.y), Color(fill_c, 0.75))
	# ticks
	var t := ceilf(min_value / minor) * minor
	while t <= max_value + 0.0001:
		var x := _x_of(t)
		var is_major := absf(fmod(absf(t) + 0.0001, major)) < 0.001
		var h := 12.0 if is_major else 6.0
		draw_line(Vector2(x, r.end.y + 3), Vector2(x, r.end.y + 3 + h), C_TICK if is_major else Color(C_TICK, 0.45), 1.0)
		if is_major:
			var lbl := String.num(t, 0 if is_equal_approx(major, roundf(major)) else 2).replace(".", ",").replace("-", "−")
			var w := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(font, Vector2(x - w / 2.0, r.end.y + 27), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(C_TICK, 0.9))
		t += minor
	# zero: a taller bright mark
	if min_value < 0.0 and max_value > 0.0:
		draw_line(Vector2(zx, r.position.y - 9), Vector2(zx, r.end.y + 17), Color(1, 1, 1, 0.85), 2.0)
	# knob with a glow
	var kc := Vector2(vx, r.position.y + r.size.y / 2.0)
	var glow := 0.35 + (0.25 * sin(_t * 6.0) if _dragging else 0.0)
	if editable:
		for i in 4:
			draw_circle(kc, 15.0 + i * 3.0, Color(fill_c, glow * (0.22 - i * 0.05)))
	var knob := Rect2(kc - Vector2(7, 13), Vector2(14, 26))
	draw_rect(knob, Color(0.85, 0.95, 1.0) if editable else Color(C_LOCK, 0.8))
	draw_line(Vector2(kc.x, kc.y - 8), Vector2(kc.x, kc.y + 8), Color(0.05, 0.1, 0.16), 2.0)
	# value bubble above the knob
	var txt := "%s %s" % [_fmt(value), unit]
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var bx := clampf(kc.x - tw / 2.0 - 7.0, 2.0, size.x - tw - 16.0)
	var bubble := Rect2(bx, 3.0, tw + 14.0, 21.0)
	draw_rect(bubble, Color(fill_c, 0.2))
	draw_rect(bubble, Color(fill_c, 0.8), false, 1.0)
	draw_string(font, Vector2(bx + 7.0, 19.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1) if editable else C_LOCK)
