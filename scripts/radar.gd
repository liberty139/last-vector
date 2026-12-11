extends Control
## The Pilot's tactical radar: a top-down map of the radar plane (metres, x right, y up).
## main.gd fills the fields every frame; the radar zooms by itself to keep everything in view.

const Mission = preload("res://scripts/mission.gd")

const C_GRID := Color(0.25, 0.82, 1.0, 0.1)
const C_TEXT := Color(0.75, 0.88, 1.0)
const C_DIM := Color(0.5, 0.62, 0.75)
const C_A := Color(1.0, 0.68, 0.42)
const C_B := Color(0.88, 0.82, 0.68)
const C_SHIP := Color(0.3, 0.9, 1.0)
const C_ALARM := Color(1.0, 0.3, 0.28)
const C_OK := Color(0.3, 1.0, 0.6)
const C_GOLD := Color(1.0, 0.75, 0.3)

var mode := "approach"        # approach (scenes 1–3) | maneuver (scene 4)
var t_ab := Mission.AB_TIME
var merged := false
var tau := 0.0
var ship_off := Vector2.ZERO
var show_vel := false
var show_paths := false
var show_mom := false
var scan_target := ""
var pred := Vector2.ZERO
var pred_state := ""          # "" | ok | bad
var corridor := false
var focus_c := false          # zoom on the collision point and the ship (scene 3 after the prediction)
var thrust := Vector2.ZERO    # Δv preview, m/s
var trail: PackedVector2Array = PackedVector2Array()

var _center := Vector2.ZERO
var _scale := 0.02            # pixels per metre
var _t := 0.0
var _font: Font


func _ready() -> void:
	clip_contents = true
	_font = get_theme_default_font()
	_snap()


func _snap() -> void:
	var v := _target_view()
	_center = v[0]
	_scale = v[1]


func _target_view() -> Array:
	var s := Mission.ship0() + ship_off
	var pts: Array = []
	var span_min := 400.0
	if mode == "maneuver":
		pts = [s, Mission.debris_pos(tau) if merged else Vector2.ZERO, s + Vector2(130, 130), s - Vector2(130, 130)]
		span_min = 300.0
	elif focus_c and not merged:
		pts = [s, Vector2.ZERO, s + (s - Vector2.ZERO) * 0.35]
		span_min = 600.0
	else:
		pts = [s, Vector2.ZERO]
		if not merged:
			pts.append(Mission.pos_before("A", t_ab))
			pts.append(Mission.pos_before("B", t_ab))
		else:
			pts.append(Mission.debris_pos(tau))
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var span := maxf(maxf(hi.x - lo.x, hi.y - lo.y), span_min)
	var px := minf(size.x, size.y) if size.x > 0.0 else 300.0
	return [(lo + hi) / 2.0, (px - 56.0) / (span * 1.12)]


func _process(delta: float) -> void:
	_t += delta
	var v := _target_view()
	var k := minf(1.0, delta * 2.5)
	_center = _center.lerp(v[0], k)
	_scale = lerpf(_scale, float(v[1]), k)
	queue_redraw()


func px(p: Vector2) -> Vector2:
	return size / 2.0 + (p - _center) * _scale * Vector2(1.0, -1.0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.025, 0.045, 0.85))
	_draw_grid()
	# radar sweep
	var c := size / 2.0
	var ang := _t * 1.2
	var r := size.length() / 2.0
	for i in 12:
		var a := ang - i * 0.035
		draw_line(c, c + Vector2(cos(a), sin(a)) * r, Color(0.25, 0.82, 1.0, 0.07 * (1.0 - i / 12.0)), 2.0)
	var s := Mission.ship0() + ship_off
	if mode == "maneuver" or corridor:
		_draw_corridor()
	if show_paths and not merged:
		for key in ["A", "B"]:
			draw_dashed_line(px(Mission.pos_before(key, t_ab)), px(Vector2.ZERO), Color(C_DIM, 0.6), 1.5, 6.0)
	if show_paths or merged:
		var cp := px(Vector2.ZERO)
		draw_line(cp + Vector2(-6, -6), cp + Vector2(6, 6), C_GOLD, 2.0)
		draw_line(cp + Vector2(-6, 6), cp + Vector2(6, -6), C_GOLD, 2.0)
		_text(cp + Vector2(-18, -6), "C", C_GOLD, 14)
	if pred_state != "" and pred.length() > 0.001:
		var col := C_ALARM if pred_state == "ok" else C_GOLD
		var far := pred.normalized() * 20000.0
		draw_line(px(Vector2.ZERO), px(far), Color(col, 0.85), 2.0)
		var lp := px(pred.normalized() * minf(Mission.ship0().length() * 0.55, 2000.0))
		_text(lp + Vector2(6, 14), "прогноз" if pred_state == "ok" else "прогноз ?", col, 13)
	if trail.size() > 1:
		for i in trail.size():
			draw_circle(px(trail[i]), 1.5, Color(C_SHIP, 0.5))
	# bodies
	if not merged:
		_draw_body("A", Mission.pos_before("A", t_ab), 10.0, C_A)
		_draw_body("B", Mission.pos_before("B", t_ab), 15.0, C_B)
	else:
		var d := Mission.debris_pos(tau)
		var dp := px(d)
		var rr := maxf(Mission.SAFE * _scale, 6.0)
		draw_circle(dp, rr, Color(C_ALARM, 0.12))
		draw_arc(dp, rr, 0, TAU, 32, Color(C_ALARM, 0.7), 1.5)
		draw_circle(dp, maxf(16.0 * _scale, 4.0), C_B)
		_text(dp + Vector2(rr + 4, 4), "ОБЛОМОК", C_ALARM, 13)
	_draw_ship(s)
	if show_mom and not merged:
		var pa := Mission.vel("A") * Mission.mass_t("A")
		var pb := Mission.vel("B") * Mission.mass_t("B")
		var cp2 := px(Vector2.ZERO)
		var k := 60.0 / (pa + pb).length()
		_arrow(cp2, cp2 + Vector2(pa.x, -pa.y) * k, Color(C_A, 0.8), 2.0)
		_arrow(cp2 + Vector2(pa.x, -pa.y) * k, cp2 + Vector2(pa.x + pb.x, -pa.y - pb.y) * k, Color(C_B, 0.8), 2.0)
		_arrow(cp2, cp2 + Vector2(pa.x + pb.x, -pa.y - pb.y) * k, C_GOLD, 3.0)
		_text(cp2 + Vector2(pa.x + pb.x, -pa.y - pb.y) * k + Vector2(4, -4), "p", C_GOLD, 15)
	if thrust.length() > 0.001:
		var sp := px(s)
		var tv := Vector2(thrust.x, -thrust.y) * 40.0
		_arrow(sp, sp + tv, C_OK, 3.0)
		_text(sp + tv + Vector2(4, -4), "Δv", C_OK, 14)


func _draw_grid() -> void:
	var steps := [50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0]
	var step := 5000.0
	for st in steps:
		if st * _scale >= 55.0:
			step = st
			break
	var lo := _center - size / 2.0 / _scale
	var hi := _center + size / 2.0 / _scale
	var x := floorf(lo.x / step) * step
	while x <= hi.x:
		var a := px(Vector2(x, 0))
		draw_line(Vector2(a.x, 0), Vector2(a.x, size.y), C_GRID, 1.0)
		x += step
	var y := floorf(lo.y / step) * step
	while y <= hi.y:
		var b := px(Vector2(0, y))
		draw_line(Vector2(0, b.y), Vector2(size.x, b.y), C_GRID, 1.0)
		y += step
	var label := ("%d км" % int(step / 1000.0)) if step >= 1000.0 else ("%d м" % int(step))
	_text(Vector2(8, size.y - 8), "клетка " + label, C_DIM, 12)
	# axis hint
	var o := Vector2(size.x - 44, size.y - 12)
	_arrow(o, o + Vector2(28, 0), C_DIM, 1.5)
	_arrow(o, o + Vector2(0, -28), C_DIM, 1.5)
	_text(o + Vector2(30, 4), "x", C_DIM, 11)
	_text(o + Vector2(-4, -31), "y", C_DIM, 11)


func _draw_body(key: String, p: Vector2, radius_m: float, col: Color) -> void:
	var c := px(p)
	var rr := maxf(radius_m * _scale, 4.5)
	draw_circle(c, rr, col)
	if scan_target == key:
		var pulse := fmod(_t * 1.5, 1.0)
		draw_arc(c, rr + 4.0 + pulse * 12.0, 0, TAU, 24, Color(C_OK, 1.0 - pulse), 1.5)
	_text(c + Vector2(rr + 4, -rr - 2), key, col, 16)
	if show_vel:
		var v := Mission.vel(key)
		var dir := Vector2(v.x, -v.y).normalized()
		_arrow(c, c + dir * 42.0, C_OK, 2.0)
		var lbl := "%d м/с" % int(v.length())
		if absf(dir.x) < 0.5:
			_text(c + dir * 30.0 + Vector2(8, 4), lbl, C_OK, 13)
		else:
			_text(c + dir * 14.0 + Vector2(0, 18), lbl, C_OK, 13)  # under the arrow: the name label is above


func _draw_ship(s: Vector2) -> void:
	var c := px(s)
	var f := -Mission.debris_v().normalized()
	var d := Vector2(f.x, -f.y)
	var n := Vector2(-d.y, d.x)
	var pts := PackedVector2Array([c + d * 9.0, c - d * 6.0 + n * 6.0, c - d * 3.0, c - d * 6.0 - n * 6.0])
	draw_colored_polygon(pts, C_SHIP)
	_text(c + Vector2(10, 14), "МЫ", C_SHIP, 13)


func _draw_corridor() -> void:
	if not merged and mode != "maneuver":
		return
	var u := Mission.debris_v().normalized()
	var n := Vector2(-u.y, u.x) * Mission.SAFE
	var a := Vector2.ZERO - u * 200.0
	var b := Mission.ship0() + u * 2000.0
	draw_line(px(a), px(b), Color(C_ALARM, 0.6), 1.5)
	for sgn in [-1.0, 1.0]:
		draw_dashed_line(px(a + n * sgn), px(b + n * sgn), Color(C_ALARM, 0.45), 1.0, 5.0)
	var lp := px(Mission.ship0() + u * 90.0 + n)
	_text(lp + Vector2(4, -4), "60 м", Color(C_ALARM, 0.9), 12)


func _arrow(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	draw_line(a, b, col, w)
	var d := b - a
	if d.length() < 2.0:
		return
	var u := d.normalized()
	var n := Vector2(-u.y, u.x)
	draw_colored_polygon(PackedVector2Array([b, b - u * 9.0 + n * 4.5, b - u * 9.0 - n * 4.5]), col)


func _text(p: Vector2, t: String, col: Color, sz: int) -> void:
	draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
