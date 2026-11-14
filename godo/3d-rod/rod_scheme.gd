extends Control

var line_start := Vector2.ZERO
var line_end := Vector2.ZERO

func _draw() -> void:
	draw_line(line_start, line_end, Color.html("737373"), 2.0, true)
