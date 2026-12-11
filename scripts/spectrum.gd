extends Control
## Spectrum strip of the scanner: 400–700 nm with the bright lines of the scanned object.
## The Scientist's terminal draws the same strips with the same colour formula.

var lines: Array = []
var _font: Font


func _ready() -> void:
	custom_minimum_size = Vector2(0, 74)
	_font = get_theme_default_font()


func setup(l: Array) -> void:
	lines = l
	queue_redraw()


## Approximate colour of light with wavelength w (nm). Same formula as wlColor() in terminal/index.html.
static func wl_color(w: float) -> Color:
	if w < 440.0:
		return Color((440.0 - w) / 60.0, 0.0, 1.0)
	if w < 490.0:
		return Color(0.0, (w - 440.0) / 50.0, 1.0)
	if w < 510.0:
		return Color(0.0, 1.0, (510.0 - w) / 20.0)
	if w < 580.0:
		return Color((w - 510.0) / 70.0, 1.0, 0.0)
	if w < 645.0:
		return Color(1.0, (645.0 - w) / 65.0, 0.0)
	return Color(1.0, 0.0, 0.0)


func _x(w: float, x0: float, x1: float) -> float:
	return x0 + (w - 400.0) / 300.0 * (x1 - x0)


func _draw() -> void:
	var x0 := 10.0
	var x1 := size.x - 10.0
	var top := 4.0
	var bot := size.y - 22.0
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.01, 0.02, 0.9))
	var x := x0
	while x < x1:
		var w := 400.0 + (x - x0) / (x1 - x0) * 300.0
		draw_rect(Rect2(x, top, 2.5, bot - top), Color(wl_color(w), 0.13))
		x += 2.0
	for w in range(400, 701, 50):
		var tx := _x(float(w), x0, x1)
		draw_line(Vector2(tx, bot), Vector2(tx, bot + 5), Color(0.6, 0.75, 0.9), 1.0)
		draw_string(_font, Vector2(tx - 12, size.y - 4), str(w), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.6, 0.75, 0.9))
	for w in range(400, 701, 10):
		var tx2 := _x(float(w), x0, x1)
		draw_line(Vector2(tx2, bot), Vector2(tx2, bot + 2), Color(0.5, 0.6, 0.7, 0.6), 1.0)
	if lines.is_empty():
		draw_string(_font, Vector2(x0 + 6, (top + bot) / 2.0 + 6), "нет данных — нажмите СКАН", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.6, 0.7, 0.8))
		return
	for l in lines:
		var lx := _x(float(l), x0, x1)
		var c := wl_color(float(l))
		draw_rect(Rect2(lx - 5, top, 10, bot - top), Color(c, 0.22))
		draw_rect(Rect2(lx - 1.5, top, 3, bot - top), c.lightened(0.35))
