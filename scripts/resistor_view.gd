extends Button
## A clickable resistor drawn with its colour bands (the astronaut describes the colours to Mission Control).

const Gen = preload("res://scripts/modules.gd")

var r_value := 0
var letter := ""
var bands: Array = []


func setup(value: int, l: String) -> void:
	r_value = value
	letter = l
	bands = Gen.bands(value)
	custom_minimum_size = Vector2(240, 82)
	text = ""
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	var cy := h * 0.6
	var font := get_theme_default_font()
	draw_string(font, Vector2(14, 24), "Резистор " + letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.8, 0.9, 1.0))
	draw_line(Vector2(16, cy), Vector2(w - 16, cy), Color(0.75, 0.75, 0.78), 3.0)
	var body := Rect2(w * 0.24, cy - 14, w * 0.52, 28)
	draw_rect(body, Color(0.86, 0.76, 0.56))
	var xs := [0.32, 0.41, 0.50, 0.66]
	for k in 3:
		var col: Color = Gen.COLORS[int(bands[k])]["c"]
		draw_rect(Rect2(w * float(xs[k]) - 6, cy - 14, 12, 28), col)
	draw_rect(Rect2(w * float(xs[3]) - 5, cy - 14, 10, 28), Color(0.85, 0.68, 0.22))
