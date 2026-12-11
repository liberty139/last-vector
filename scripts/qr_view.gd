extends Control
## Draws a QR code (white quiet zone included) for the given text.

const QR = preload("res://scripts/qr.gd")

var text := "":
	set(v):
		if v != text:
			text = v
			_mods = QR.encode(v) if v != "" else []
			queue_redraw()
var _mods: Array = []


func _draw() -> void:
	var s := minf(size.x, size.y)
	draw_rect(Rect2(Vector2.ZERO, Vector2(s, s)), Color.WHITE)
	if _mods.is_empty():
		return
	var n: int = _mods.size()
	var cell := s / float(n + 8)
	for y in n:
		for x in n:
			if _mods[y][x]:
				draw_rect(Rect2((x + 4) * cell, (y + 4) * cell, cell + 0.5, cell + 0.5), Color(0.01, 0.03, 0.06))
