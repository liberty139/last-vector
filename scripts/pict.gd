extends Control
## Small pictogram for a module panel: a coloured spring or a coolant tank.

var kind := "spring"
var col := Color.WHITE


func setup(k: String, c: Color) -> void:
	kind = k
	col = c
	custom_minimum_size = Vector2(120, 120)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.05, 0.08, 0.9))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.25, 0.82, 1.0, 0.5), false, 1.5)
	if kind == "spring":
		var x0 := 18.0
		var x1 := w - 14.0
		var cy := h * 0.5
		var turns := 6
		var pts := PackedVector2Array()
		for i in turns * 2 + 1:
			var x := lerpf(x0 + 10.0, x1 - 10.0, float(i) / float(turns * 2))
			var y := cy + (-22.0 if i % 2 == 0 else 22.0)
			if i == 0 or i == turns * 2:
				y = cy
			pts.append(Vector2(x, y))
		draw_rect(Rect2(x0 - 8, cy - 30, 6, 60), Color(0.6, 0.65, 0.7))
		draw_line(Vector2(x0 - 2, cy), pts[0], col, 4.0)
		draw_polyline(pts, col, 4.0, true)
		draw_line(pts[pts.size() - 1], Vector2(x1, cy), col, 4.0)
		draw_rect(Rect2(x1, cy - 14, 6, 28), Color(0.6, 0.65, 0.7))
	else:
		var r := Rect2(w * 0.2, h * 0.12, w * 0.46, h * 0.76)
		draw_rect(r, Color(0.15, 0.18, 0.22))
		var fill := Rect2(r.position.x + 4, r.position.y + r.size.y * 0.3, r.size.x - 8, r.size.y * 0.7 - 4)
		draw_rect(fill, col)
		draw_rect(r, Color(0.7, 0.8, 0.9), false, 2.0)
		draw_line(Vector2(w * 0.82, h * 0.15), Vector2(w * 0.82, h * 0.78), Color(0.85, 0.85, 0.85), 4.0)
		draw_circle(Vector2(w * 0.82, h * 0.83), 8.0, Color(1.0, 0.3, 0.3))
		draw_line(Vector2(w * 0.82, h * 0.55), Vector2(w * 0.82, h * 0.8), Color(1.0, 0.3, 0.3), 4.0)
